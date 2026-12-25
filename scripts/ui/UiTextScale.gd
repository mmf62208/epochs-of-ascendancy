# scripts/ui/UiTextScale.gd
class_name UiTextScale
extends RefCounted

## Player-facing UI text scale. Display-only (user://), never part of sim saves.
const CFG_PATH := "user://ui_text_scale.cfg"
const SECTION := "ui"
const KEY := "text_scale"
const KEY_SIZE := "text_size"
const MIN_SCALE := 0.85
const MAX_SCALE := 1.45
const DEFAULT_SCALE := 1.0
const SIZE_STANDARD := "standard"
const SIZE_LARGE := "large"
const SIZE_EXTRA_LARGE := "extra_large"
const SIZE_IDS: PackedStringArray = ["standard", "large", "extra_large"]
const SIZE_LABELS: PackedStringArray = ["Standard", "Large", "Extra Large"]
const SCALE_STANDARD := 1.00
const SCALE_LARGE := 1.15
const SCALE_EXTRA_LARGE := 1.30
const FLOOR_STANDARD := 14
const FLOOR_LARGE := 16
const FLOOR_EXTRA_LARGE := 18

static var _loaded := false
static var _scale := DEFAULT_SCALE
static var _size_id := SIZE_STANDARD


static func get_scale() -> float:
	_ensure_loaded()
	return _scale


static func get_text_size_id() -> String:
	_ensure_loaded()
	return _size_id


static func px(base: int) -> int:
	_ensure_loaded()
	return maxi(12, int(round(float(base) * _scale)))


static func secondary_floor() -> int:
	_ensure_loaded()
	if _scale >= 1.25:
		return FLOOR_EXTRA_LARGE
	if _scale >= 1.10:
		return FLOOR_LARGE
	return FLOOR_STANDARD


static func secondary_px(base: int = 14) -> int:
	return maxi(secondary_floor(), px(base))


static func tooltip_px() -> int:
	return secondary_px(14)


static func set_scale(value: float) -> void:
	var next := clampf(value, MIN_SCALE, MAX_SCALE)
	_ensure_loaded()
	if is_equal_approx(next, _scale):
		return
	_scale = next
	_size_id = _id_for_scale(_scale)
	_save()
	_broadcast()


static func set_text_size_id(value: String) -> void:
	var next := _normalize_size_id(value)
	_ensure_loaded()
	var next_scale := _scale_for_id(next)
	if next == _size_id and is_equal_approx(next_scale, _scale):
		return
	_size_id = next
	_scale = next_scale
	_save()
	_broadcast()


static func reset_for_test() -> void:
	_scale = DEFAULT_SCALE
	_size_id = SIZE_STANDARD
	_loaded = true


static func reload_from_disk() -> void:
	_loaded = false
	_ensure_loaded()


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
		_sync_size_option(parent)
	)
	if insert_after != null and insert_after.get_parent() == parent:
		parent.add_child(row)
		parent.move_child(row, insert_after.get_index() + 1)
	else:
		parent.add_child(row)
	return row


static func attach_text_size_row(parent: Node, insert_after: Node = null) -> Control:
	if parent == null or not is_instance_valid(parent):
		return null
	if parent.has_node("UiTextSizeRow"):
		_sync_size_option(parent)
		return parent.get_node("UiTextSizeRow") as Control
	var row := HBoxContainer.new()
	row.name = "UiTextSizeRow"
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0, 32)
	var lab := Label.new()
	lab.name = "UiTextSizeLabel"
	lab.text = "Text Size / Readability"
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(lab)
	row.add_child(lab)
	var opt := OptionButton.new()
	opt.name = "UiTextSizeOption"
	opt.focus_mode = Control.FOCUS_ALL
	opt.custom_minimum_size = Vector2(140, 0)
	opt.tooltip_text = "Minimum size for secondary, bonus, and tooltip text. Live, no restart."
	for i in range(SIZE_LABELS.size()):
		opt.add_item(SIZE_LABELS[i], i)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_filter_option(opt)
	opt.select(_index_of_size(get_text_size_id()))
	opt.item_selected.connect(func(idx: int) -> void:
		if idx < 0 or idx >= SIZE_IDS.size():
			return
		set_text_size_id(SIZE_IDS[idx])
		_sync_slider(parent)
	)
	row.add_child(opt)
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
	var size_row := attach_text_size_row(parent, hdr as Node)
	attach_settings_row(parent, size_row if size_row != null else hdr as Node)


static func attach_from_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var pin := tree.root.find_child("SettingsPin", true, false)
	var parent: Node = pin
	if parent == null:
		parent = tree.root.find_child("AudioSettings", true, false)
	if parent == null:
		return
	var size_row := attach_text_size_row(parent)
	attach_settings_row(parent, size_row)


static func _sync_value_label(lab: Label, value: float) -> void:
	if lab == null:
		return
	lab.text = "%d%%" % int(round(value * 100.0))


static func _sync_size_option(parent: Node) -> void:
	if parent == null:
		return
	var opt := parent.find_child("UiTextSizeOption", true, false) as OptionButton
	if opt == null:
		return
	var idx := _index_of_size(get_text_size_id())
	if idx >= 0 and opt.selected != idx:
		opt.select(idx)


static func _sync_slider(parent: Node) -> void:
	if parent == null:
		return
	var slider := parent.find_child("UiTextScaleSlider", true, false) as HSlider
	if slider != null and not is_equal_approx(slider.value, get_scale()):
		slider.set_value_no_signal(get_scale())
	var val := parent.find_child("UiTextScaleValue", true, false) as Label
	_sync_value_label(val, get_scale())


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		_scale = DEFAULT_SCALE
		_size_id = SIZE_STANDARD
		return
	_scale = clampf(float(cfg.get_value(SECTION, KEY, DEFAULT_SCALE)), MIN_SCALE, MAX_SCALE)
	var stored_size := str(cfg.get_value(SECTION, KEY_SIZE, ""))
	if stored_size != "":
		_size_id = _normalize_size_id(stored_size)
		_scale = _scale_for_id(_size_id)
	else:
		_size_id = _id_for_scale(_scale)


static func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)
	cfg.set_value(SECTION, KEY, _scale)
	cfg.set_value(SECTION, KEY_SIZE, _size_id)
	cfg.save(CFG_PATH)


static func _broadcast() -> void:
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.refresh_tooltip_theme()
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	tree.call_group("eoa_ui_text_scale", "on_ui_text_scale_changed", _scale)
	ProvinceConstructionReadability.polish_in_tree(tree)


static func _normalize_size_id(value: String) -> String:
	var raw := value.strip_edges().to_lower().replace(" ", "_")
	match raw:
		"large":
			return SIZE_LARGE
		"extra_large", "xl", "extra-large", "extralarge":
			return SIZE_EXTRA_LARGE
		_:
			return SIZE_STANDARD


static func _scale_for_id(size_id: String) -> float:
	match size_id:
		SIZE_LARGE:
			return SCALE_LARGE
		SIZE_EXTRA_LARGE:
			return SCALE_EXTRA_LARGE
		_:
			return SCALE_STANDARD


static func _id_for_scale(value: float) -> String:
	if value >= 1.25:
		return SIZE_EXTRA_LARGE
	if value >= 1.10:
		return SIZE_LARGE
	return SIZE_STANDARD


static func _index_of_size(size_id: String) -> int:
	for i in range(SIZE_IDS.size()):
		if SIZE_IDS[i] == size_id:
			return i
	return 0
