# scripts/ui/UiScaleSettings.gd
class_name UiScaleSettings
extends RefCounted

## Player-facing HUD / window UI scale. Display-only (user://), never part of sim saves.
const CFG_PATH := "user://ui_scale.cfg"
const SECTION := "ui"
const KEY := "scale_id"
const DEFAULT_ID := "auto"
const GROUP := "eoa_ui_scale"

const REF_WIDTH := 1920.0
const REF_HEIGHT := 1080.0
const AUTO_MIN := 1.0
const AUTO_MAX := 2.0
const MANUAL_MIN := 0.85
const MANUAL_MAX := 1.50

const PRESET_IDS: PackedStringArray = [
	"auto",
	"85",
	"100",
	"115",
	"125",
	"140",
	"150",
]
const PRESET_LABELS: PackedStringArray = [
	"Auto",
	"85%",
	"100%",
	"115%",
	"125%",
	"140%",
	"150%",
]

static var _loaded := false
static var _id := DEFAULT_ID
static var _last_applied_factor := 1.0


static func get_id() -> String:
	_ensure_loaded()
	return _id


static func get_label() -> String:
	var idx := _index_of(get_id())
	if idx < 0:
		return "Auto"
	return PRESET_LABELS[idx]


static func last_applied_factor() -> float:
	return _last_applied_factor


static func set_id(value: String) -> void:
	var next := _normalize_id(value)
	_ensure_loaded()
	var changed := next != _id
	_id = next
	if changed:
		_save()
	apply_to_current_window()
	_broadcast()


static func reset_for_test() -> void:
	_id = DEFAULT_ID
	_loaded = true
	_last_applied_factor = 1.0


static func reload_from_disk() -> void:
	_loaded = false
	_ensure_loaded()


## Deterministic Auto formula. Never scales below 100% so 1280×800 / 1920×1080
## stay crisp and unclipped. 2560×1440 → ~1.333; 3840×2160 → 2.0.
static func compute_auto_factor(viewport_size: Vector2, screen_scale: float = 1.0) -> float:
	var w := maxf(1.0, viewport_size.x)
	var h := maxf(1.0, viewport_size.y)
	var sx := w / REF_WIDTH
	var sy := h / REF_HEIGHT
	var by_res := maxf(AUTO_MIN, minf(sx, sy))
	var dpi := maxf(1.0, screen_scale)
	return clampf(by_res * dpi, AUTO_MIN, AUTO_MAX)


static func factor_for_id(scale_id: String, viewport_size: Vector2, screen_scale: float = 1.0) -> float:
	var id := _normalize_id(scale_id)
	if id == "auto":
		return compute_auto_factor(viewport_size, screen_scale)
	return clampf(_manual_factor(id), MANUAL_MIN, MANUAL_MAX)


static func resolve_factor(viewport_size: Vector2, screen_scale: float = 1.0) -> float:
	return factor_for_id(get_id(), viewport_size, screen_scale)


static func apply_to_window(win: Window, viewport_override: Vector2 = Vector2.ZERO, screen_scale: float = -1.0) -> float:
	if win == null or not is_instance_valid(win):
		return 1.0
	var size := viewport_override
	if size.x < 8.0 or size.y < 8.0:
		size = Vector2(win.size)
	if size.x < 8.0 or size.y < 8.0:
		var vis := win.get_visible_rect().size
		if vis.x >= 8.0:
			size = vis
	var dpi := screen_scale
	if dpi < 0.0:
		dpi = _screen_scale()
	var factor := resolve_factor(size, dpi)
	_last_applied_factor = factor
	if is_equal_approx(factor, 1.0):
		# Native pixels: 1280×800 TopInfoBar / popups stay unclipped.
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		win.content_scale_factor = 1.0
		win.content_scale_size = Vector2i(0, 0)
		return factor
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.content_scale_factor = 1.0
	var logical := Vector2i(
		maxi(1, int(round(size.x / factor))),
		maxi(1, int(round(size.y / factor)))
	)
	win.content_scale_size = logical
	return factor


static func apply_to_current_window() -> float:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return 1.0
	var win := tree.root as Window
	if win == null:
		return 1.0
	return apply_to_window(win)


## Follow the native window even if Godot missed the resize notification.
## Applies to the title screen and gameplay alike. display_override lets
## headless tests simulate a native size that differs from the root viewport.
static func sync_window_to_display(win: Window, display_override: Vector2i = Vector2i.ZERO) -> bool:
	if win == null or not is_instance_valid(win):
		return false
	var actual := display_override
	var wid := DisplayServer.MAIN_WINDOW_ID
	if actual == Vector2i.ZERO:
		wid = win.get_window_id()
		if wid == DisplayServer.INVALID_WINDOW_ID:
			return false
		actual = DisplayServer.window_get_size(wid)
	if win.size == actual or actual.x < 8 or actual.y < 8:
		return false
	# Only a mismatch reaches these checks; matching sizes do nothing.
	if display_override == Vector2i.ZERO:
		if DisplayServer.window_get_mode(wid) == DisplayServer.WINDOW_MODE_MINIMIZED:
			return false
		if Engine.is_embedded_in_editor():
			return false
	win.size = actual
	apply_to_window(win)
	return true


static func attach_settings_row(parent: Node, insert_after: Node = null) -> Control:
	if parent == null or not is_instance_valid(parent):
		return null
	if parent.has_node("UiScaleRow"):
		_sync_option(parent.get_node("UiScaleRow") as Control)
		return parent.get_node("UiScaleRow") as Control
	var row := HBoxContainer.new()
	row.name = "UiScaleRow"
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0, 32)
	var lab := Label.new()
	lab.name = "UiScaleLabel"
	lab.text = "UI Scale"
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(lab)
	row.add_child(lab)
	var opt := OptionButton.new()
	opt.name = "UiScaleOption"
	opt.focus_mode = Control.FOCUS_ALL
	opt.custom_minimum_size = Vector2(120, 0)
	opt.tooltip_text = "Scale HUD chrome for high-DPI / 4K. Auto leaves 1280×800 and 1080p at 100%."
	for i in range(PRESET_LABELS.size()):
		opt.add_item(PRESET_LABELS[i], i)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_filter_option(opt)
	opt.select(_index_of(get_id()))
	opt.item_selected.connect(func(idx: int) -> void:
		if idx < 0 or idx >= PRESET_IDS.size():
			return
		set_id(PRESET_IDS[idx])
	)
	row.add_child(opt)
	if insert_after != null and insert_after.get_parent() == parent:
		parent.add_child(row)
		parent.move_child(row, insert_after.get_index() + 1)
	else:
		parent.add_child(row)
	return row


static func attach_to_command_center(menu: Node) -> void:
	var parent := _settings_parent(menu)
	if parent == null:
		return
	var hdr: Node = menu.find_child("GameSettingsHeader", true, false) if menu != null else null
	if hdr == null and menu != null:
		hdr = menu.find_child("SettingsHeader", true, false)
	attach_settings_row(parent, hdr)


static func attach_from_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var pin := tree.root.find_child("SettingsPin", true, false)
	if pin != null:
		attach_settings_row(pin)
		return
	var audio := tree.root.find_child("AudioSettings", true, false)
	if audio != null:
		attach_settings_row(audio)


static func _settings_parent(menu: Node) -> Node:
	if menu == null or not is_instance_valid(menu):
		return null
	var hdr: Node = menu.find_child("GameSettingsHeader", true, false)
	if hdr == null:
		hdr = menu.find_child("SettingsHeader", true, false)
	if hdr == null:
		hdr = menu.find_child("AudioSettings", true, false)
	if hdr != null:
		return hdr.get_parent()
	var pin: Node = menu.find_child("SettingsPin", true, false)
	return pin if pin != null else menu


static func _sync_option(row: Control) -> void:
	if row == null:
		return
	var opt := row.get_node_or_null("UiScaleOption") as OptionButton
	if opt == null:
		return
	var idx := _index_of(get_id())
	if idx >= 0 and opt.selected != idx:
		opt.select(idx)


static func _broadcast() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	tree.call_group(GROUP, "on_ui_scale_changed", _last_applied_factor)


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		_id = DEFAULT_ID
		return
	_id = _normalize_id(str(cfg.get_value(SECTION, KEY, DEFAULT_ID)))


static func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)
	cfg.set_value(SECTION, KEY, _id)
	cfg.save(CFG_PATH)


static func _normalize_id(value: String) -> String:
	var raw := value.strip_edges().to_lower().replace("%", "")
	if raw == "auto" or raw == "default":
		return "auto"
	if _index_of(raw) >= 0:
		return raw
	return DEFAULT_ID


static func _index_of(scale_id: String) -> int:
	for i in range(PRESET_IDS.size()):
		if PRESET_IDS[i] == scale_id:
			return i
	return 0


static func _manual_factor(scale_id: String) -> float:
	match scale_id:
		"85":
			return 0.85
		"100":
			return 1.00
		"115":
			return 1.15
		"125":
			return 1.25
		"140":
			return 1.40
		"150":
			return 1.50
		_:
			return 1.00


static func _screen_scale() -> float:
	if DisplayServer.has_method("screen_get_scale"):
		return maxf(1.0, float(DisplayServer.screen_get_scale()))
	return 1.0
