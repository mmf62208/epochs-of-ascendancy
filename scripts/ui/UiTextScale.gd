# scripts/ui/UiTextScale.gd
class_name UiTextScale
extends RefCounted

## Player-facing UI text scale. Display-only (user://), never part of sim saves.
const CFG_PATH := "user://ui_text_scale.cfg"
const SECTION := "ui"
const KEY := "text_scale"
const MIN_SCALE := 0.85
const MAX_SCALE := 1.45
const DEFAULT_SCALE := 1.0

static var _loaded := false
static var _scale := DEFAULT_SCALE


static func get_scale() -> float:
	_ensure_loaded()
	return _scale


static func px(base: int) -> int:
	_ensure_loaded()
	return maxi(12, int(round(float(base) * _scale)))


static func set_scale(value: float) -> void:
	var next := clampf(value, MIN_SCALE, MAX_SCALE)
	_ensure_loaded()
	if is_equal_approx(next, _scale):
		return
	_scale = next
	_save()
	_broadcast()


static func attach_settings_row(parent: Node, insert_after: Node = null) -> Control:
	if parent == null or not is_instance_valid(parent):
		return null
	if parent.has_node("UiTextScaleRow"):
		return parent.get_node("UiTextScaleRow") as Control
	var row := HBoxContainer.new()
	row.name = "UiTextScaleRow"
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0, 32)
	var lab := Label.new()
	lab.name = "UiTextScaleLabel"
	lab.text = "UI Text Size"
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(lab)
	row.add_child(lab)
	var slider := HSlider.new()
	slider.name = "UiTextScaleSlider"
	slider.min_value = MIN_SCALE
	slider.max_value = MAX_SCALE
	slider.step = 0.05
	slider.value = get_scale()
	slider.custom_minimum_size = Vector2(160, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.tooltip_text = "Scale UI text in lists, pickers, and panels. Does not change simulation."
	row.add_child(slider)
	var val := Label.new()
	val.name = "UiTextScaleValue"
	val.custom_minimum_size = Vector2(48, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(val)
	_sync_value_label(val, get_scale())
	row.add_child(val)
	slider.value_changed.connect(func(v: float) -> void:
		set_scale(v)
		_sync_value_label(val, v)
		lab.add_theme_font_size_override("font_size", px(14))
		val.add_theme_font_size_override("font_size", px(14))
	)
	if insert_after != null and insert_after.get_parent() == parent:
		parent.add_child(row)
		parent.move_child(row, insert_after.get_index() + 1)
	else:
		parent.add_child(row)
	return row


static func attach_to_command_center(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	var hdr: Node = menu.find_child("GameSettingsHeader", true, false)
	if hdr == null:
		hdr = menu.find_child("SettingsHeader", true, false)
	if hdr == null:
		hdr = menu.find_child("AudioSettings", true, false)
	var parent: Node = hdr.get_parent() if hdr != null else menu.find_child("SettingsPin", true, false)
	if parent == null:
		parent = menu
	attach_settings_row(parent, hdr as Node)


static func _sync_value_label(lab: Label, value: float) -> void:
	if lab == null:
		return
	lab.text = "%d%%" % int(round(value * 100.0))


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		_scale = DEFAULT_SCALE
		return
	_scale = clampf(float(cfg.get_value(SECTION, KEY, DEFAULT_SCALE)), MIN_SCALE, MAX_SCALE)


static func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)
	cfg.set_value(SECTION, KEY, _scale)
	cfg.save(CFG_PATH)


static func _broadcast() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	tree.call_group("eoa_ui_text_scale", "on_ui_text_scale_changed", _scale)
