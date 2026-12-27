# scripts/ui/map/MapProvinceSearch.gd
## Type-ahead province / city search with camera fly-to.
extends HBoxContainer

const IX1_HUB_ID := 710417
const IX1_BONN_ID := 710416
const IX1_LEVERKUSEN_ID := 710418
const LINE_NAME := "SearchLineEdit"
const GO_NAME := "SearchGoButton"
const SUBMIT_GUARD_MS := 180
## Space in the box still types (province names have spaces). Pause is the map.
const SEARCH_PAUSE_HINT := "Click the map, then Space pauses"
## Live Search must resolve Köln / Cologne / Koln / Koeln to the Rhineland hub.
const SEARCH_ALIASES := {
	"cologne": IX1_HUB_ID,
	"koln": IX1_HUB_ID,
	"koeln": IX1_HUB_ID,
	"köln": IX1_HUB_ID,
	"bonn": IX1_BONN_ID,
	"leverkusen": IX1_LEVERKUSEN_ID,
	"neuss": 710413,
	"rhein-kreis neuss": 710413,
	"mettmann": 710412,
	"duisburg": 710402,
	"dusseldorf": 710401,
	"düsseldorf": 710401,
	"berlin": 710300,
	"paris": 710707,
	"roma": 710963,
	"rome": 710963,
	"tokyo": 903995,
	"london": 711414,
}
## Guide examples only. Folded query must match exactly. Live border / war /
## distance tie-break must not move these as the session changes.
## "chn east" is not here: the Japan guide does not name CHN East.
const GUIDE_FIXED_NAMES: Dictionary = {
	"chn south": 902633,
}

var _map_renderer: Node = null
var _line: LineEdit = null
var _go: Button = null
var _names: Dictionary = {}  # lower / folded name -> first pid (index-built flag)
var _folded_names: Dictionary = {}  # ascii-folded key -> first pid
var _name_pids: Dictionary = {}  # key -> Array of every pid that uses that name
var _known_pids: Dictionary = {}  # pid -> true, for exact-id lookup
var _submit_guard_msec: int = 0
var _last_live_submit_pid: int = -1
## Frame until which a deferred grab must not undo Esc or a map click.
var _suppress_line_grab_frame: int = -1
## Frame until which a deferred map-press unfocus must not undo a Search click.
var _keep_line_focus_frame: int = -1
## Opens on a user click in the box. Closes on Esc, Enter/Go, a result pick,
## or a map press outside the chrome. While open, a printable key that arrives
## with the line unfocused is inserted here so it cannot set speed or a map hotkey.
var _typing_session: bool = false


func _ready() -> void:
	ensure_chrome_visible()


## Esc layer: a focused Search line (empty or not) or a visible results list.
## One Esc unfocuses Search and must not open Paused. Idle Esc (unfocused)
## still opens the pause menu.
func typing_session_open() -> bool:
	return _typing_session


func end_typing_session() -> void:
	_typing_session = false


func esc_layer_open() -> bool:
	# A click started a session even if a later release stole LineEdit focus.
	# That Esc still closes Search and must not open Paused.
	if _typing_session:
		return true
	var results := get_node_or_null("SearchResults") as CanvasItem
	if results != null and is_instance_valid(results) and results.visible:
		return true
	if _line != null and is_instance_valid(_line) and _line.has_focus():
		return true
	return false


func _line_grab_blocked() -> bool:
	return Engine.get_process_frames() <= _suppress_line_grab_frame


func _block_line_grab() -> void:
	# This frame and the next: gui_input and a deferred grab run after _input.
	_suppress_line_grab_frame = Engine.get_process_frames() + 1


func dismiss_esc_layer() -> void:
	# Close the layer and drop the query. The next Esc (Search unfocused)
	# can open the pause menu.
	_typing_session = false
	_block_line_grab()
	var results := get_node_or_null("SearchResults") as CanvasItem
	if results != null and is_instance_valid(results):
		results.visible = false
	if _line != null and is_instance_valid(_line):
		_line.text = ""
	_release_line_focus()


## Click-to-type. A near miss on the search chrome still focuses the line so
## a real key (and xdotool) lands in the field. Does not clear the query.
## A left click on the box always focuses, even right after Go / a result
## pick / Esc — those only block the leftover deferred grab, not a new click.
func focus_for_typing(from_user_click: bool = false) -> void:
	if from_user_click:
		_typing_session = true
		_suppress_line_grab_frame = -1
		# This frame and the next: inspector layout / leftover `_release_search_focus`
		# from a map click must not undo typable focus before the next key.
		_keep_line_focus_frame = Engine.get_process_frames() + 1
	elif _line_grab_blocked():
		return
	ensure_chrome_visible()
	if _line == null or not is_instance_valid(_line):
		return
	_line.focus_mode = Control.FOCUS_ALL
	_line.editable = true
	_line.mouse_filter = Control.MOUSE_FILTER_STOP
	_line.grab_focus()
	call_deferred("_grab_search_line_focus")


## True after a user click on the Search box, while typable focus must stick.
func keep_click_focus() -> bool:
	return Engine.get_process_frames() <= _keep_line_focus_frame


func has_typable_focus() -> bool:
	return _line != null and is_instance_valid(_line) and _line.has_focus()


func _grab_search_line_focus() -> void:
	if _line_grab_blocked() and not keep_click_focus():
		return
	if not is_inside_tree():
		return
	if _line == null or not is_instance_valid(_line):
		return
	_line.focus_mode = Control.FOCUS_ALL
	_line.editable = true
	_line.grab_focus()


## Drop LineEdit focus. Also drop a result-row button that grabbed focus
## after `pressed`, so hotkeys are not left inside the search chrome.
func _release_line_focus() -> void:
	_block_line_grab()
	_keep_line_focus_frame = -1
	if _line != null and is_instance_valid(_line) and _line.has_focus():
		_line.release_focus()
	if _go != null and is_instance_valid(_go) and _go.has_focus():
		_go.release_focus()
	var vp := get_viewport()
	if vp != null:
		var fo: Control = vp.gui_get_focus_owner()
		if fo != null and is_instance_valid(fo) and (_line == fo or _go == fo or fo is LineEdit or fo is TextEdit or fo is CodeEdit or is_ancestor_of(fo)):
			vp.gui_release_focus()
	MapViewInput.restore_map_nav_after_chrome(vp)
	if not is_queued_for_deletion():
		call_deferred("_deferred_restore_map_nav")


func _deferred_restore_map_nav() -> void:
	if keep_click_focus() or _typing_session:
		return
	MapViewInput.restore_map_nav_after_chrome(get_viewport())


func _release_focus_after_result_pick() -> void:
	# Keep SearchResults visible so the next Esc still closes search before
	# the inspector. Focus itself must not stay in the field or the row.
	_release_line_focus()


func _is_escape_key(key: InputEventKey) -> bool:
	if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
		return true
	if key.key_label == KEY_ESCAPE:
		return true
	if int(key.unicode) == 27:
		return true
	return key.is_action_pressed("ui_cancel")


func _campaign_title_owns_escape() -> bool:
	# Living title handles its own Esc. Do not swallow it from the search line.
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var n: Node = tree.root.find_child("LivingTitleBoot", true, false)
	if n == null or not is_instance_valid(n) or bool(n.get("_closed")):
		return false
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return false
	return true


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if _go != null and is_instance_valid(_go) and _go.get_global_rect().has_point(mb.global_position):
		return
	var results := get_node_or_null("SearchResults") as Control
	if results != null and results.visible and results.get_global_rect().has_point(mb.global_position):
		return
	focus_for_typing(true)


func _input(event: InputEvent) -> void:
	# Enter after living title / +6d: LineEdit text_submitted can no-op if focus is stale.
	# Esc must release focus here. LineEdit::gui_input only unedits and accepts
	# ui_cancel, so the field stayed focused and hotkeys never returned.
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event
	if not key.pressed or key.echo:
		return
	if _is_escape_key(key):
		if _campaign_title_owns_escape():
			return
		if not esc_layer_open():
			return
		dismiss_esc_layer()
		var vp_esc: Viewport = get_viewport()
		if vp_esc != null:
			vp_esc.set_input_as_handled()
		return
	if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		if _line == null or not is_instance_valid(_line):
			return
		if not _line.has_focus() and not _search_owns_focus() and not _typing_session:
			return
		_on_submit(_line.text)
		_release_line_focus()
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.set_input_as_handled()
		return
	_consume_typing_session_key(key)


func bind(map_renderer: Node, _camera: Camera2D) -> void:
	_map_renderer = map_renderer
	ensure_chrome_visible()
	rebuild_index()


func rebuild_index() -> void:
	_rebuild_index()


static func fold_search_key(s: String) -> String:
	## NFC/NFD + ASCII fallback so live "Koln" / "Köln" / "Cologne" all hit 710417.
	var t: String = s.strip_edges().to_lower()
	t = t.replace("ö", "o").replace("ä", "a").replace("ü", "u").replace("ß", "ss")
	t = t.replace("é", "e").replace("è", "e").replace("ê", "e").replace("ë", "e")
	t = t.replace("á", "a").replace("à", "a").replace("â", "a")
	t = t.replace("í", "i").replace("ì", "i").replace("î", "i")
	t = t.replace("ó", "o").replace("ò", "o").replace("ô", "o")
	t = t.replace("ú", "u").replace("ù", "u").replace("û", "u")
	t = t.replace("ç", "c").replace("ñ", "n").replace("ø", "o")
	t = t.replace("\u0308", "").replace("\u0301", "").replace("\u0300", "").replace("\u0302", "")
	return t


func ensure_chrome_visible(min_width: float = -1.0) -> void:
	## Stay-alive / hatch: LineEdit+Go must paint and accept focus.
	## Play c82233c8: visible/focusable/live flags were 1 but drawn height was
	## 0 on a CanvasLayer parent — force actual child sizes here.
	## Play 48e4fe20: first paint was live then TopInfoBar Steel/Al reflow
	## dropped overlay chrome — keep forced geometry when re-hosted in-flow.
	## min_width lets the 1280 strip keep Search beside resource chips.
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = true
	modulate = Color(1, 1, 1, 1)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 0
	z_as_relative = true
	clip_contents = false
	var w := 308.0
	if min_width > 0.0:
		w = min_width
	elif custom_minimum_size.x >= 88.0 and custom_minimum_size.x < 308.0:
		w = custom_minimum_size.x
	custom_minimum_size = Vector2(w, 32)
	size = Vector2(maxf(size.x, w), maxf(size.y, 32.0))
	add_theme_constant_override("separation", 6)
	_ensure_live_controls()
	if _line != null:
		_style_search_line(_line)
	if _go != null:
		_style_search_go(_go)
	_force_child_geometry()


func _ensure_live_controls() -> void:
	if _line == null or not is_instance_valid(_line):
		_line = get_node_or_null(LINE_NAME) as LineEdit
	if _line == null:
		_line = LineEdit.new()
		_line.name = LINE_NAME
		add_child(_line)
	var host_w := custom_minimum_size.x
	if host_w > 0.0 and host_w < 200.0:
		_line.placeholder_text = "Search"
	else:
		_line.placeholder_text = "Search province..."
	_line.tooltip_text = SEARCH_PAUSE_HINT
	_style_search_line(_line)
	if not _line.text_submitted.is_connected(_on_submit):
		_line.text_submitted.connect(_on_submit)
	if not _line.text_changed.is_connected(_on_search_text_changed):
		_line.text_changed.connect(_on_search_text_changed)
	if not _line.gui_input.is_connected(_on_line_gui_input):
		_line.gui_input.connect(_on_line_gui_input)

	if _go == null or not is_instance_valid(_go):
		_go = get_node_or_null(GO_NAME) as Button
	if _go == null:
		_go = Button.new()
		_go.name = GO_NAME
		add_child(_go)
	_go.text = "Go"
	_style_search_go(_go)
	# Press-on-down so leftover map-pan / pick-block cannot eat button-up.
	_go.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	if not _go.pressed.is_connected(_on_go_pressed):
		_go.pressed.connect(_on_go_pressed)
	if not _go.button_down.is_connected(_on_go_pressed):
		_go.button_down.connect(_on_go_pressed)
	if not _go.gui_input.is_connected(_on_go_gui_input):
		_go.gui_input.connect(_on_go_gui_input)


func _chrome_widths() -> Vector2:
	var host_w := custom_minimum_size.x
	if host_w < 32.0:
		host_w = maxf(size.x, 308.0)
	var go_w := 48.0
	var sep := 8.0
	var line_floor := 88.0
	if host_w < 180.0:
		go_w = 36.0
		sep = 4.0
		line_floor = 48.0
	elif host_w < 220.0:
		go_w = 40.0
		sep = 6.0
	var line_w := maxf(line_floor, host_w - go_w - sep)
	return Vector2(line_w, go_w)


func _force_child_geometry() -> void:
	var widths := _chrome_widths()
	if _line != null and is_instance_valid(_line):
		_line.expand_to_text_length = false
		_line.custom_minimum_size = Vector2(widths.x, 28)
		_line.size = Vector2(_line.custom_minimum_size.x, 28)
		_line.visible = true
	if _go != null and is_instance_valid(_go):
		_go.custom_minimum_size = Vector2(widths.y, 28)
		_go.size = Vector2(widths.y, 28)
		_go.visible = true
	reset_size()
	queue_sort()
	if _line != null and is_instance_valid(_line):
		_line.force_update_transform()
	if _go != null and is_instance_valid(_go):
		_go.force_update_transform()


func _style_search_line(line: LineEdit) -> void:
	line.process_mode = Node.PROCESS_MODE_ALWAYS
	line.visible = true
	line.modulate = Color(1, 1, 1, 1)
	line.custom_minimum_size = Vector2(180, 28)
	var widths := _chrome_widths()
	if widths.x + 0.5 < 180.0:
		line.custom_minimum_size = Vector2(widths.x, 28)
	line.size = Vector2(line.custom_minimum_size.x, 28)
	line.mouse_filter = Control.MOUSE_FILTER_STOP
	line.focus_mode = Control.FOCUS_ALL
	line.editable = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.16, 0.96)
	sb.border_color = Color(0.2, 0.9, 1, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	var side := 4.0 if widths.x < 120.0 else 8.0
	sb.content_margin_left = side
	sb.content_margin_right = side
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	if widths.x < 140.0:
		line.add_theme_font_size_override("font_size", 12)
	line.add_theme_stylebox_override("normal", sb)
	line.add_theme_stylebox_override("focus", sb)
	line.add_theme_color_override("font_color", Color(0.95, 0.96, 1, 1))
	line.add_theme_color_override("font_placeholder_color", Color(0.7, 0.78, 0.9, 0.85))


func _style_search_go(btn: Button) -> void:
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.visible = true
	btn.modulate = Color(1, 1, 1, 1)
	var widths := _chrome_widths()
	btn.custom_minimum_size = Vector2(widths.y, 28)
	btn.size = Vector2(widths.y, 28)
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.focus_mode = Control.FOCUS_NONE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.22, 0.34, 0.98)
	sb.border_color = Color(0.2, 0.9, 1, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_color_override("font_color", Color(0.95, 0.96, 1, 1))


func _search_owns_focus() -> bool:
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var fo: Control = vp.gui_get_focus_owner()
	if fo == null:
		return false
	return fo == _line or fo == _go or is_ancestor_of(fo)


func _on_line_gui_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event
	if not key.pressed or key.echo:
		return
	if _is_escape_key(key):
		if _campaign_title_owns_escape() or not esc_layer_open():
			return
		dismiss_esc_layer()
		accept_event()
		return
	if key.keycode != KEY_ENTER and key.keycode != KEY_KP_ENTER:
		return
	_on_submit(_line.text if _line != null else "")
	_release_line_focus()
	accept_event()


func _on_go_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	_on_go_pressed()
	accept_event()


func _rebuild_index() -> void:
	_names.clear()
	_folded_names.clear()
	_name_pids.clear()
	_known_pids.clear()
	var sl: Node = get_node_or_null("/root/ScenarioLoader")
	var city_layer: Dictionary = {}
	if sl != null:
		if "province_city_layer" in sl:
			var raw_city: Variant = sl.get("province_city_layer")
			if raw_city is Dictionary:
				city_layer = raw_city
		if city_layer.has("provinces") and city_layer["provinces"] is Dictionary:
			city_layer = city_layer["provinces"]
		if "provinces" in sl:
			var sl_provs: Variant = sl.get("provinces")
			if sl_provs is Dictionary:
				for pid_var in (sl_provs as Dictionary).keys():
					_index_province(int(pid_var), (sl_provs as Dictionary)[pid_var], city_layer)
	# MapRenderer.provinces may exist after ScenarioLoader was still empty at bind.
	if _map_renderer != null and "provinces" in _map_renderer:
		var mr_provs: Variant = _map_renderer.get("provinces")
		if mr_provs is Dictionary:
			for pid_var2 in (mr_provs as Dictionary).keys():
				_index_province(int(pid_var2), (mr_provs as Dictionary)[pid_var2], city_layer)
	# City-layer rows can exist even when a Province object is late.
	for city_key in city_layer.keys():
		_index_city_entry(int(str(city_key)), city_layer.get(city_key))
	for alias_key in SEARCH_ALIASES.keys():
		_index_name(str(alias_key), int(SEARCH_ALIASES[alias_key]))


func _index_province(pid: int, p: Variant, city_layer: Dictionary) -> void:
	if p == null or not (p is Object):
		return
	var obj: Object = p as Object
	if "name" in obj:
		_index_name(str(obj.get("name")), pid)
	_index_name(str(pid), pid)
	var entry: Variant = city_layer.get(str(pid), {})
	_index_city_entry(pid, entry)


func _index_city_entry(pid: int, entry: Variant) -> void:
	if pid < 0 or not (entry is Dictionary):
		return
	var ed: Dictionary = entry
	_index_name(str(ed.get("city_name", "")), pid)
	var cities: Variant = ed.get("cities", [])
	if cities is Array:
		for c in cities:
			if c is Dictionary:
				_index_name(str((c as Dictionary).get("name", "")), pid)
			else:
				_index_name(str(c), pid)


func _index_name(raw: String, pid: int) -> void:
	var key: String = raw.strip_edges().to_lower()
	if key == "":
		return
	_remember_name_pid(key, pid)
	var folded: String = fold_search_key(key)
	if folded != "":
		_remember_name_pid(folded, pid)


func _remember_name_pid(key: String, pid: int) -> void:
	if key.is_empty() or pid < 0:
		return
	_known_pids[pid] = true
	if not _names.has(key):
		_names[key] = pid
	var folded: String = fold_search_key(key)
	if folded != "" and not _folded_names.has(folded):
		_folded_names[folded] = pid
	var rows: Array = _pid_rows(_name_pids.get(key, []))
	if not rows.has(pid):
		rows.append(pid)
	_name_pids[key] = rows


func _pid_rows(raw: Variant) -> Array:
	if raw is Array:
		return (raw as Array).duplicate()
	return []


func _on_go_pressed() -> void:
	_ensure_live_controls()
	_typing_session = false
	_on_submit(_line.text if _line != null else "")
	_release_line_focus()


func _printable_char(key: InputEventKey) -> String:
	if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return ""
	var u := int(key.unicode)
	if u >= 32 and u != 127:
		return String.chr(u)
	var code := int(key.keycode)
	if code >= KEY_KP_0 and code <= KEY_KP_9:
		return str(code - int(KEY_KP_0))
	if code == KEY_KP_PERIOD:
		return "."
	if code == KEY_KP_SUBTRACT:
		return "-"
	if code >= KEY_SPACE and code <= KEY_ASCIITILDE:
		return String.chr(code)
	return ""


## Focus was stolen mid-query (reparent, deferred release, inspector layout).
## Put the character in the box and eat the key before speed / map hotkeys.
func _consume_typing_session_key(key: InputEventKey) -> bool:
	if not _typing_session:
		return false
	if _line == null or not is_instance_valid(_line):
		return false
	if _line.has_focus():
		return false
	# Space pauses unless the caret is in the field. A stale session (the line
	# already lost focus) must not insert that Space or mark it handled.
	if key.keycode == KEY_SPACE or key.physical_keycode == KEY_SPACE:
		_typing_session = false
		_release_line_focus()
		return false
	var ch := _printable_char(key)
	if ch == "":
		return false
	_line.focus_mode = Control.FOCUS_ALL
	_line.editable = true
	_line.mouse_filter = Control.MOUSE_FILTER_STOP
	_line.grab_focus()
	if _line.has_method("deselect"):
		_line.deselect()
	_line.insert_text_at_caret(ch)
	_refresh_search_results(_line.text)
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
	return true


func _on_search_text_changed(text: String) -> void:
	_refresh_search_results(text)


func _ensure_results_panel() -> VBoxContainer:
	var results := get_node_or_null("SearchResults") as VBoxContainer
	if results != null and is_instance_valid(results):
		return results
	# A previous harness may have mounted a non-box SearchResults. Replace it
	# only when it is not already the live list.
	var stray := get_node_or_null("SearchResults")
	if stray != null and is_instance_valid(stray):
		return null
	results = VBoxContainer.new()
	results.name = "SearchResults"
	results.visible = false
	results.mouse_filter = Control.MOUSE_FILTER_STOP
	results.top_level = true
	results.z_index = 200
	results.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(results)
	return results


func _hide_search_results() -> void:
	var results := get_node_or_null("SearchResults") as CanvasItem
	if results != null and is_instance_valid(results):
		results.visible = false


func _refresh_search_results(text: String) -> void:
	var results := _ensure_results_panel()
	if results == null:
		return
	# free() now, not queue_free(). The next key would otherwise add a second
	# SearchResultRow while the old one is still named, and Godot renames the
	# live row so the click target disappears.
	for child in results.get_children():
		child.free()
	var q := text.strip_edges()
	if q.is_empty():
		results.visible = false
		return
	if _names.is_empty():
		_rebuild_index()
	var pid := resolve_search_query(q)
	if pid < 0:
		results.visible = false
		return
	var row := Button.new()
	row.name = "SearchResultRow"
	row.text = "%s · %d" % [q, pid]
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.focus_mode = Control.FOCUS_ALL
	row.custom_minimum_size = Vector2(220, 28)
	row.size = Vector2(220, 28)
	row.set_meta("eoa_search_pid", pid)
	# Row pick opens the inspector and leaves the list up, so the next Esc
	# still closes search before the inspector. Focus is released (deferred,
	# after the button grabs it). Enter / Go hide the list (see _on_submit).
	row.pressed.connect(_on_result_row_pressed.bind(pid))
	results.add_child(row)
	results.visible = true
	results.custom_minimum_size = Vector2(220, 32)
	results.size = Vector2(220, 36)
	if _line != null and is_instance_valid(_line):
		var line_rect := _line.get_global_rect()
		results.global_position = line_rect.position + Vector2(0, line_rect.size.y + 2.0)
	results.move_to_front()


func _on_result_row_pressed(pid: int) -> void:
	_typing_session = false
	_go_to_province(pid)
	call_deferred("_release_focus_after_result_pick")


func _on_submit(text: String) -> void:
	# Enter / Go commit the query and close the search layer. A result-row
	# click does not come through here, so the list stays an Esc layer.
	_typing_session = false
	_hide_search_results()
	var now: int = Time.get_ticks_msec()
	if now - _submit_guard_msec < SUBMIT_GUARD_MS:
		_release_line_focus()
		return
	_submit_guard_msec = now
	# Debug console: "declare war on POL". Release builds never take this branch.
	if OS.is_debug_build():
		var declared: Dictionary = WarStateDomain.debug_console_declare(text)
		if bool(declared.get("handled", false)):
			_release_line_focus()
			return
	_ensure_live_controls()
	if _names.is_empty():
		_rebuild_index()
	var pid: int = resolve_search_query(text)
	if pid < 0:
		_rebuild_index()
		pid = resolve_search_query(text)
	_last_live_submit_pid = pid
	if pid < 0:
		_toast_search_miss(text)
		_release_line_focus()
		return
	_go_to_province(pid)
	_release_line_focus()
	call_deferred("_deferred_restore_map_nav")


func submit_from_live_ui(text: String) -> int:
	## Same path the live LineEdit Enter / Go button use (not resolve-only).
	_ensure_live_controls()
	if _line != null:
		_line.text = text
	_submit_guard_msec = 0
	_on_submit(text)
	return _last_live_submit_pid


func press_go_button() -> int:
	_ensure_live_controls()
	_submit_guard_msec = 0
	_on_go_pressed()
	return _last_live_submit_pid


func get_search_line() -> LineEdit:
	_ensure_live_controls()
	return _line


func get_go_button() -> Button:
	_ensure_live_controls()
	return _go


func last_live_submit_pid() -> int:
	return _last_live_submit_pid


func resolve_search_query(text: String) -> int:
	return _resolve_search_pid(fold_search_key(text) if text.strip_edges() != "" else "")


func _resolve_search_pid(q: String) -> int:
	var raw: String = q.strip_edges().to_lower()
	if raw.is_empty():
		return -1
	var folded: String = fold_search_key(raw)
	var id_text := raw
	if id_text.begins_with("#"):
		id_text = id_text.substr(1).strip_edges()
	if id_text.is_valid_int():
		var as_pid: int = int(id_text)
		if as_pid == IX1_HUB_ID or as_pid == IX1_BONN_ID or as_pid == IX1_LEVERKUSEN_ID:
			return as_pid
		if _known_pids.has(as_pid):
			return as_pid
	var guided := _guide_fixed_pid(folded)
	if guided > 0:
		return guided
	var exact: Array = _search_exact_pids(raw, folded)
	if not exact.is_empty():
		return _best_search_pid(exact)
	if SEARCH_ALIASES.has(raw):
		return int(SEARCH_ALIASES[raw])
	if SEARCH_ALIASES.has(folded):
		return int(SEARCH_ALIASES[folded])
	# Prefer exact capital / IX-1 aliases (Berlin / Paris / Köln / Cologne).
	if folded.length() >= 3:
		for alias_key in SEARCH_ALIASES.keys():
			var ak: String = str(alias_key)
			if ak.begins_with(raw) or fold_search_key(ak).begins_with(folded):
				return int(SEARCH_ALIASES[alias_key])
	var prefix: Array = []
	var substr: Array = []
	for name_key in _name_pids.keys():
		var nk: String = str(name_key)
		var fk: String = fold_search_key(nk)
		var is_prefix := nk.begins_with(raw) or (not folded.is_empty() and fk.begins_with(folded))
		var is_sub := (raw in nk) or (not folded.is_empty() and folded in fk)
		if not is_prefix and not is_sub:
			continue
		for pid_v in _pid_rows(_name_pids.get(name_key, [])):
			var pid := int(pid_v)
			if is_prefix:
				if not prefix.has(pid):
					prefix.append(pid)
			elif not substr.has(pid):
				substr.append(pid)
	if not prefix.is_empty():
		return _best_search_pid(prefix)
	if not substr.is_empty():
		return _best_search_pid(substr)
	return -1


func _guide_fixed_pid(folded: String) -> int:
	if folded.is_empty() or not GUIDE_FIXED_NAMES.has(folded):
		return -1
	return int(GUIDE_FIXED_NAMES[folded])


func _search_exact_pids(raw: String, folded: String) -> Array:
	var out: Array = []
	for pid_v in _pid_rows(_name_pids.get(raw, [])):
		var pid := int(pid_v)
		if not out.has(pid):
			out.append(pid)
	if folded != raw:
		for pid_v2 in _pid_rows(_name_pids.get(folded, [])):
			var pid2 := int(pid_v2)
			if not out.has(pid2):
				out.append(pid2)
	return out


## Exact-name ties: next to the player, then a country at war or targeted,
## then nearest the capital, then the lowest pid. A wide prefix skips the
## map walk and keeps the lowest pid.
func _best_search_pid(pids: Array) -> int:
	if pids.is_empty():
		return -1
	if pids.size() == 1:
		return int(pids[0])
	if pids.size() > 48:
		var low := int(pids[0])
		for wide_v in pids:
			var wide := int(wide_v)
			if wide < low:
				low = wide
		return low
	var player := _search_player_tag()
	var cap := _search_capital_pid(player)
	var best := int(pids[0])
	for i in range(1, pids.size()):
		var pid := int(pids[i])
		if _search_pid_beats(pid, best, player, cap):
			best = pid
	return best


func _search_pid_beats(pid: int, other: int, player: String, cap: int) -> bool:
	var score := _search_relevance(pid, player)
	var other_score := _search_relevance(other, player)
	if score != other_score:
		return score > other_score
	var dist := _search_dist2(pid, cap)
	var other_dist := _search_dist2(other, cap)
	if not is_equal_approx(dist, other_dist):
		return dist < other_dist
	return pid < other


func _search_player_tag() -> String:
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		return str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	return ""


func _search_capital_pid(player: String) -> int:
	if player.is_empty() or typeof(CapitulationDomain) == TYPE_NIL:
		return -1
	return int(CapitulationDomain.resolve_capital(player))


func _search_relevance(pid: int, player: String) -> int:
	var score := 0
	if _search_borders_player(pid, player):
		score += 1000000
	if _search_owner_is_war_or_target(pid, player):
		score += 10000
	return score


func _search_borders_player(pid: int, player: String) -> bool:
	if player.is_empty() or pid <= 0 or typeof(MapManager) == TYPE_NIL:
		return false
	if not MapManager.has_method("get_adjacent_provinces") or not MapManager.has_method("get_province"):
		return false
	var nbs: Array = MapManager.get_adjacent_provinces(pid, true)
	for nb in nbs:
		var p: Province = MapManager.get_province(int(nb))
		if p == null:
			continue
		var own := str(p.owner_tag).strip_edges().to_upper()
		var ctrl := str(p.controller_tag).strip_edges().to_upper()
		if own == player or ctrl == player:
			return true
	return false


func _search_owner_is_war_or_target(pid: int, player: String) -> bool:
	if player.is_empty() or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return false
	var p: Province = MapManager.get_province(pid)
	if p == null:
		return false
	var own := str(p.owner_tag).strip_edges().to_upper()
	var ctrl := str(p.controller_tag).strip_edges().to_upper()
	if typeof(WarStateDomain) == TYPE_NIL:
		return false
	if (not own.is_empty() and bool(WarStateDomain.is_at_war(player, own))) \
			or (not ctrl.is_empty() and bool(WarStateDomain.is_at_war(player, ctrl))):
		return true
	if (not own.is_empty() and bool(WarStateDomain.player_has_justify(own))) \
			or (not ctrl.is_empty() and bool(WarStateDomain.player_has_justify(ctrl))):
		return true
	var sug: Dictionary = WarStateDomain.suggest_player_target()
	var stag := str(sug.get("tag", "")).strip_edges().to_upper()
	if not stag.is_empty() and (stag == own or stag == ctrl):
		return true
	return false


func _search_dist2(pid: int, cap: int) -> float:
	if cap <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province_centroid"):
		return 0.0
	var a := MapManager.get_province_centroid(pid)
	var b := MapManager.get_province_centroid(cap)
	if a == Vector2.ZERO or b == Vector2.ZERO:
		return 0.0
	return a.distance_squared_to(b)


func _resolve_map_renderer() -> Node:
	if _map_renderer != null and is_instance_valid(_map_renderer):
		return _map_renderer
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null and tree.current_scene != null:
		mr = tree.current_scene.find_child("MapRenderer", true, false)
	if mr != null:
		_map_renderer = mr
	return _map_renderer


func _go_to_province(pid: int) -> void:
	var mr: Node = _resolve_map_renderer()
	var opened: bool = false
	if mr != null and mr.has_method("open_province_inspector_from_search"):
		opened = bool(mr.call("open_province_inspector_from_search", pid))
	elif mr != null and mr.has_method("focus_province_by_id"):
		opened = bool(mr.call("focus_province_by_id", pid, "soft"))
	if not opened:
		if mr == null:
			_toast_search_unbound(pid)
		else:
			_toast_inspector_failed(pid)
	var vp := get_viewport()
	if vp != null:
		vp.gui_release_focus()
	MapViewInput.restore_map_nav_after_chrome(vp)


func release_focus_if_click_outside(global_pos: Vector2) -> bool:
	if keep_click_focus():
		return false
	if not _typing_session and not has_typable_focus() and not esc_layer_open():
		if _line != null and is_instance_valid(_line) and _line.has_focus():
			pass
		else:
			return false
	if get_global_rect().grow(6.0).has_point(global_pos):
		return false
	var results := get_node_or_null("SearchResults") as Control
	if results != null and results.visible and results.get_global_rect().grow(4.0).has_point(global_pos):
		return false
	end_typing_session()
	_release_line_focus()
	return true


func _unhandled_input(event: InputEvent) -> void:
	# Map click outside Search chrome ends the typing session so LineEdit
	# cannot keep WASD / edge-pan / drag blocked after Go or inspector Close.
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if release_focus_if_click_outside(mb.global_position):
		MapViewInput.restore_map_nav_after_chrome(get_viewport())


func _toast_search_miss(text: String) -> void:
	var q: String = text.strip_edges()
	var msg: String = "No province match — type a name, then Go" if q == "" else "No province match for '%s'" % q
	_emit_search_toast(msg, true)
	var vp := get_viewport()
	if vp != null:
		vp.gui_release_focus()


func _toast_inspector_failed(pid: int) -> void:
	_emit_search_toast("Search found %d but province inspector did not open" % pid, true)


func _toast_search_unbound(pid: int) -> void:
	_emit_search_toast("Search is not bound to the map (pid %d)" % pid, true)


func _emit_search_toast(msg: String, is_error: bool) -> void:
	var mr: Node = _resolve_map_renderer()
	if mr != null and mr.has_method("_show_inspector_toast"):
		mr.call("_show_inspector_toast", msg, 2.4, is_error)
	elif typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
		LeaderEventUI.show_toast(msg, 2.4, is_error)


func select_province_by_id(pid: int) -> void:
	_go_to_province(pid)
