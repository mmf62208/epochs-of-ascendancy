# scripts/ui/DomainDesignPopup.gd
## Multi-domain designer duties UI: land / naval / air / space.
extends Window

const DOMAINS: Array[String] = ["land", "naval", "air", "space"]

var _current_tag: String = "USA"
var _domain: String = "land"
var _selected_base: String = ""
var _selected_modules: Dictionary = {}
var _doctrine_key: String = "rugged_redundancy"

var _domain_option: OptionButton
var _base_option: OptionButton
var _doctrine_option: OptionButton
var _symbol_option: OptionButton
var _strength_slider: HSlider
var _org_slider: HSlider
var _preview: TextureRect
var _modules_container: VBoxContainer
var _stats_label: Label
var _symbol_id: String = "medium_tank"
var _strength_v: float = 1.0
var _org_v: float = 1.0
var _mode_existing: OptionButton
var _template_option: OptionButton
var _template_row: HBoxContainer
var _count_spin: SpinBox
var _priority_option: OptionButton
var _deploy_option: OptionButton
var _refit_check: CheckBox
var _mobility_option: OptionButton
var _armor_add_option: OptionButton
var _support_option: OptionButton
var _support2_option: OptionButton
var _inf_bn_spin: SpinBox
var _tank_bn_spin: SpinBox
var _mobility_row: HBoxContainer
var _armor_add_row: HBoxContainer
var _support_row: HBoxContainer
var _support2_row: HBoxContainer
var _inf_bn_row: HBoxContainer
var _tank_bn_row: HBoxContainer
var _physics_btn: Button

const DOMAIN_SYMBOLS := {
	"land": ["infantry", "light_tank", "medium_tank", "heavy_tank", "artillery"],
	"naval": ["destroyer", "cruiser", "submarine", "carrier"],
	"air": ["fighter", "bomber"],
	"space": ["rocket"],
}

const DOMAIN_BASES := {
	"land": ["chassis_medium_tank", "chassis_light_tank", "chassis_heavy_tank", "infantry_kit"],
	"naval": ["hull_destroyer", "hull_cruiser", "hull_submarine", "hull_carrier"],
	"air": ["airframe_fighter", "airframe_bomber", "airframe_cas", "airframe_recon"],
	"space": ["bus_satellite", "bus_station", "bus_corvette", "bus_launch"],
}

const DOMAIN_MODULES := {
	"land": ["main_gun_medium", "engine_diesel", "radio_set", "armor_skirts", "coax_mg", "optics_basic"],
	"naval": ["naval_gun_main", "torpedo_tubes", "sonar_array", "aa_battery", "engine_steam", "damage_control"],
	"air": ["cannon_wing", "engine_radial", "radar_set", "bomb_racks", "self_sealing_tanks", "drop_tanks"],
	"space": ["solar_array", "sensor_array", "life_support_basic", "nuclear_thermal_engine", "railgun_space", "fuel_cell_electric"],
}

const DOMAIN_DOCTRINES := {
	"land": "rugged_redundancy",
	"naval": "compartmentalized_survivability",
	"air": "lightweight_performance",
	"space": "lightweight_performance",
}


func _ready() -> void:
	title = "Unit Designer"
	transient = true
	exclusive = true
	wrap_controls = false
	min_size = Vector2i(560, 720)
	size = Vector2i(560, 720)
	close_requested.connect(queue_free)
	_build_ui()
	_clamp_to_viewport()
	_refresh_for_domain()


## Keep the window inside a 1280×800 Play viewport (title/chrome allowance 48 px).
## Use the root/DisplayServer size, not this Window's own 1×1 sub-viewport.
func _clamp_to_viewport() -> void:
	var vh := 800
	var vw := 1280
	var ds := DisplayServer.window_get_size()
	if ds.x >= 200 and ds.y >= 200:
		vw = ds.x
		vh = ds.y
	else:
		var t := get_tree()
		if t != null and t.root != null:
			var r := t.root.get_visible_rect()
			if r.size.x >= 200.0 and r.size.y >= 200.0:
				vw = int(r.size.x)
				vh = int(r.size.y)
	var max_h: int = maxi(vh - 48, 480)
	var want := Vector2i(mini(560, maxi(vw - 40, 360)), mini(720, max_h))
	min_size = want
	size = want


func _autoload(n: String) -> Node:
	var t := get_tree()
	if t == null or t.root == null:
		return null
	return t.root.get_node_or_null("/root/" + n)


func set_player_tag(tag: String) -> void:
	_current_tag = tag.strip_edges().to_upper()
	if _current_tag.is_empty():
		_current_tag = "USA"
	_refresh_title()
	_refresh_organize_options()


func _nation_display_name() -> String:
	var mm := _autoload("MapManager")
	if mm != null and mm.has_method("country_display_name"):
		var n := str(mm.call("country_display_name", _current_tag)).strip_edges()
		if not n.is_empty():
			return n
	return _current_tag


func _refresh_title() -> void:
	# Ink 3.1: em dash, nation display name, no domain in the window title.
	title = "Unit Designer — %s" % _nation_display_name()


func set_domain(domain: String) -> void:
	var d := domain.strip_edges().to_lower()
	if DOMAINS.has(d):
		_domain = d
		if _domain_option:
			var idx := DOMAINS.find(d)
			if idx >= 0:
				_domain_option.select(idx)
		_refresh_for_domain()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	var outer := ScrollContainer.new()
	outer.name = "DesignerScroll"
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(outer)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 12)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_top", 12)
	pad.add_theme_constant_override("margin_bottom", 12)
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_child(col)

	var hdr := Label.new()
	hdr.text = "Use an existing template or create a new one. New units train over days; existing templates send equipment to the field (org/readiness/strength dip until ready). Deploy on a core province."
	hdr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(hdr)

	var row_dom := HBoxContainer.new()
	row_dom.add_child(_make_lbl("Domain:"))
	_domain_option = OptionButton.new()
	for d in DOMAINS:
		_domain_option.add_item(str(d).capitalize())
	_domain_option.select(0)
	_domain_option.item_selected.connect(_on_domain_selected)
	row_dom.add_child(_domain_option)
	_physics_btn = Button.new()
	_physics_btn.name = "PhysicsReadoutP1Btn"
	_physics_btn.text = "Physics readout (P1)"
	_physics_btn.visible = false
	_physics_btn.pressed.connect(_on_physics_readout_pressed)
	row_dom.add_child(_physics_btn)
	col.add_child(row_dom)

	var row_base := HBoxContainer.new()
	row_base.add_child(_make_lbl("Base:"))
	_base_option = OptionButton.new()
	_base_option.item_selected.connect(_on_base_selected)
	row_base.add_child(_base_option)
	col.add_child(row_base)

	var row_doc := HBoxContainer.new()
	row_doc.add_child(_make_lbl("Doctrine:"))
	_doctrine_option = OptionButton.new()
	_doctrine_option.add_item("Rugged Redundancy")
	_doctrine_option.set_item_metadata(0, "rugged_redundancy")
	_doctrine_option.add_item("Lightweight Performance")
	_doctrine_option.set_item_metadata(1, "lightweight_performance")
	_doctrine_option.add_item("Compartmentalized Survivability")
	_doctrine_option.set_item_metadata(2, "compartmentalized_survivability")
	_doctrine_option.item_selected.connect(_on_doctrine_selected)
	row_doc.add_child(_doctrine_option)
	col.add_child(row_doc)

	var row_sym := HBoxContainer.new()
	row_sym.add_child(_make_lbl("Symbol:"))
	_symbol_option = OptionButton.new()
	_symbol_option.item_selected.connect(_on_symbol_selected)
	row_sym.add_child(_symbol_option)
	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(40, 40)
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row_sym.add_child(_preview)
	col.add_child(row_sym)

	var row_str := HBoxContainer.new()
	row_str.add_child(_make_lbl("Strength:"))
	_strength_slider = HSlider.new()
	_strength_slider.min_value = 0.4
	_strength_slider.max_value = 1.0
	_strength_slider.step = 0.05
	_strength_slider.value = 1.0
	_strength_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_strength_slider.value_changed.connect(_on_strength_changed)
	row_str.add_child(_strength_slider)
	col.add_child(row_str)

	var row_org := HBoxContainer.new()
	row_org.add_child(_make_lbl("Org:"))
	_org_slider = HSlider.new()
	_org_slider.min_value = 0.4
	_org_slider.max_value = 1.0
	_org_slider.step = 0.05
	_org_slider.value = 1.0
	_org_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_org_slider.value_changed.connect(_on_org_changed)
	row_org.add_child(_org_slider)
	col.add_child(row_org)

	_mobility_row = HBoxContainer.new()
	_mobility_row.add_child(_make_lbl("Mobility:"))
	_mobility_option = OptionButton.new()
	_mobility_option.add_item("Foot")
	_mobility_option.set_item_metadata(0, "foot")
	_mobility_option.add_item("Motorcycle")
	_mobility_option.set_item_metadata(1, "motorcycle")
	_mobility_option.add_item("Truck")
	_mobility_option.set_item_metadata(2, "truck")
	_mobility_option.add_item("Half-track")
	_mobility_option.set_item_metadata(3, "halftrack")
	_mobility_option.select(0)
	_mobility_option.item_selected.connect(func(_i: int) -> void: _update_stats())
	_mobility_row.add_child(_mobility_option)
	col.add_child(_mobility_row)

	_armor_add_row = HBoxContainer.new()
	_armor_add_row.add_child(_make_lbl("Vehicles:"))
	_armor_add_option = OptionButton.new()
	_armor_add_option.add_item("None")
	_armor_add_option.set_item_metadata(0, "")
	_armor_add_option.add_item("Light tank")
	_armor_add_option.set_item_metadata(1, "light_tank")
	_armor_add_option.add_item("Medium tank")
	_armor_add_option.set_item_metadata(2, "medium_tank")
	_armor_add_option.add_item("Heavy tank")
	_armor_add_option.set_item_metadata(3, "heavy_tank")
	_armor_add_option.select(0)
	_armor_add_option.item_selected.connect(func(_i: int) -> void: _update_stats())
	_armor_add_row.add_child(_armor_add_option)
	col.add_child(_armor_add_row)

	_inf_bn_row = HBoxContainer.new()
	_inf_bn_row.add_child(_make_lbl("Infantry bns:"))
	_inf_bn_spin = SpinBox.new()
	_inf_bn_spin.min_value = 1
	_inf_bn_spin.max_value = 6
	_inf_bn_spin.step = 1
	_inf_bn_spin.value = 3
	_inf_bn_spin.value_changed.connect(func(_v: float) -> void: _update_stats())
	_inf_bn_row.add_child(_inf_bn_spin)
	col.add_child(_inf_bn_row)

	_tank_bn_row = HBoxContainer.new()
	_tank_bn_row.add_child(_make_lbl("Tank bns:"))
	_tank_bn_spin = SpinBox.new()
	_tank_bn_spin.min_value = 0
	_tank_bn_spin.max_value = 3
	_tank_bn_spin.step = 1
	_tank_bn_spin.value = 1
	_tank_bn_spin.value_changed.connect(func(_v: float) -> void: _update_stats())
	_tank_bn_row.add_child(_tank_bn_spin)
	col.add_child(_tank_bn_row)

	_support_row = HBoxContainer.new()
	_support_row.add_child(_make_lbl("Support:"))
	_support_option = OptionButton.new()
	_fill_support_option(_support_option)
	_support_option.item_selected.connect(func(_i: int) -> void: _update_stats())
	_support_row.add_child(_support_option)
	col.add_child(_support_row)

	_support2_row = HBoxContainer.new()
	_support2_row.add_child(_make_lbl("Support 2:"))
	_support2_option = OptionButton.new()
	_fill_support_option(_support2_option)
	_support2_option.item_selected.connect(func(_i: int) -> void: _update_stats())
	_support2_row.add_child(_support2_option)
	col.add_child(_support2_row)

	var org_hdr := Label.new()
	org_hdr.text = "Organize / recruit"
	col.add_child(org_hdr)

	var row_mode := HBoxContainer.new()
	row_mode.add_child(_make_lbl("Template:"))
	_mode_existing = OptionButton.new()
	_mode_existing.add_item("New template")
	_mode_existing.add_item("Existing template")
	_mode_existing.select(0)
	_mode_existing.item_selected.connect(_on_mode_selected)
	row_mode.add_child(_mode_existing)
	col.add_child(row_mode)

	_template_row = HBoxContainer.new()
	_template_row.add_child(_make_lbl("Existing:"))
	_template_option = OptionButton.new()
	_template_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_template_option.item_selected.connect(_on_existing_template_selected)
	_template_row.add_child(_template_option)
	_template_row.visible = false
	col.add_child(_template_row)

	var row_cnt := HBoxContainer.new()
	row_cnt.add_child(_make_lbl("Count:"))
	_count_spin = SpinBox.new()
	_count_spin.min_value = 1
	_count_spin.max_value = 8
	_count_spin.step = 1
	_count_spin.value = 1
	row_cnt.add_child(_count_spin)
	col.add_child(row_cnt)

	var row_pri := HBoxContainer.new()
	row_pri.add_child(_make_lbl("Priority:"))
	_priority_option = OptionButton.new()
	_priority_option.add_item("Field units first")
	_priority_option.set_item_metadata(0, "field")
	_priority_option.add_item("New units first")
	_priority_option.set_item_metadata(1, "new")
	_priority_option.select(0)
	row_pri.add_child(_priority_option)
	col.add_child(row_pri)

	var row_dep := HBoxContainer.new()
	row_dep.add_child(_make_lbl("Deploy:"))
	_deploy_option = OptionButton.new()
	_deploy_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_dep.add_child(_deploy_option)
	col.add_child(row_dep)

	_refit_check = CheckBox.new()
	_refit_check.text = "Also refit fielded units (equipment in transit)"
	_refit_check.visible = false
	col.add_child(_refit_check)

	var mod_hdr := Label.new()
	mod_hdr.text = "Modules"
	col.add_child(mod_hdr)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 80)
	col.add_child(scroll)
	_modules_container = VBoxContainer.new()
	_modules_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_modules_container)

	_stats_label = Label.new()
	_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_stats_label)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	var cancel := Button.new()
	cancel.name = "CancelBtn"
	cancel.text = "Cancel"
	cancel.pressed.connect(queue_free)
	btns.add_child(cancel)
	var finalize_btn := Button.new()
	finalize_btn.name = "FieldOnMapBtn"
	finalize_btn.text = "Field on map"
	finalize_btn.pressed.connect(_on_finalize)
	btns.add_child(finalize_btn)
	col.add_child(btns)


func _on_domain_selected(i: int) -> void:
	if i >= 0 and i < DOMAINS.size():
		set_domain(DOMAINS[i])


func _on_base_selected(i: int) -> void:
	if _base_option:
		_selected_base = _base_option.get_item_text(i)
		_update_stats()


func _on_doctrine_selected(i: int) -> void:
	if _doctrine_option:
		_doctrine_key = str(_doctrine_option.get_item_metadata(i))
		_update_stats()


func _on_symbol_selected(i: int) -> void:
	if _symbol_option:
		_symbol_id = str(_symbol_option.get_item_metadata(i))
		_refresh_symbol_preview()
		_update_stats()


func _on_strength_changed(v: float) -> void:
	_strength_v = clampf(v, 0.4, 1.0)
	_update_stats()


func _on_org_changed(v: float) -> void:
	_org_v = clampf(v, 0.4, 1.0)
	_update_stats()


func _on_mode_selected(i: int) -> void:
	var existing := i == 1
	if _template_row:
		_template_row.visible = existing
	if _refit_check:
		_refit_check.visible = existing
	if existing:
		_apply_stored_template()
	_update_stats()


func _on_existing_template_selected(_i: int) -> void:
	_apply_stored_template()
	_update_stats()


func _select_option_by_meta(opt: OptionButton, value: String) -> void:
	if opt == null:
		return
	var want := str(value).strip_edges()
	for i in range(opt.item_count):
		if str(opt.get_item_metadata(i)) == want:
			opt.select(i)
			return


func _apply_stored_template() -> void:
	if _template_option == null or _template_option.item_count <= 0:
		return
	var did := str(_template_option.get_item_metadata(_template_option.selected)).strip_edges()
	if did.is_empty():
		return
	var blob: Dictionary = {}
	var dm: Node = _autoload("DesignManager")
	if dm != null and dm.has_method("composition_from_design"):
		blob = dm.call("composition_from_design", _current_tag, did) as Dictionary
	if blob.is_empty():
		return
	var vis := str(blob.get("visual_archetype", "")).strip_edges()
	if not vis.is_empty() and _symbol_option:
		_select_option_by_meta(_symbol_option, vis)
		_symbol_id = vis
		_refresh_symbol_preview()
	_select_option_by_meta(_mobility_option, str(blob.get("mobility", "foot")))
	_select_option_by_meta(_armor_add_option, str(blob.get("armor_element", "")))
	var supports: PackedStringArray = PackedStringArray()
	for part in str(blob.get("support", "")).split(","):
		var s := part.strip_edges().to_lower()
		if not s.is_empty() and s != "none" and not supports.has(s):
			supports.append(s)
	if _support_option:
		_select_option_by_meta(_support_option, supports[0] if supports.size() > 0 else "")
	if _support2_option:
		_select_option_by_meta(_support2_option, supports[1] if supports.size() > 1 else "")
	if _inf_bn_spin:
		_inf_bn_spin.value = clampi(int(blob.get("infantry_bns", 1)), 1, 6)
	if _tank_bn_spin:
		_tank_bn_spin.value = clampi(int(blob.get("tank_bns", 0)), 0, 3)


func _refresh_organize_options() -> void:
	if _template_option:
		_template_option.clear()
		var ids: Array = []
		var dm: Node = _autoload("DesignManager")
		if dm != null and dm.has_method("get_active_designs"):
			ids = dm.call("get_active_designs", _current_tag, _domain)
		if ids.is_empty() and dm != null and dm.has_method("get_custom_design_ids"):
			ids = dm.call("get_custom_design_ids", _current_tag, _domain)
		if ids.is_empty():
			match _domain:
				"naval":
					ids = ["hull_destroyer"]
				"air":
					ids = ["airframe_fighter"]
				"space":
					ids = ["bus_satellite"]
				_:
					ids = ["panzer_iii_j_medium", "infantry_kit"]
		var n_ids := 0
		for did in ids:
			if n_ids >= 40:
				break
			var sid := str(did)
			_template_option.add_item(sid.replace("_", " "))
			_template_option.set_item_metadata(_template_option.item_count - 1, sid)
			n_ids += 1
		if _template_option.item_count > 0:
			_template_option.select(0)
	if _deploy_option:
		_deploy_option.clear()
		var cores: Array = []
		var lm: Node = _autoload("LeaderManager")
		if lm != null and lm.has_method("list_core_deploy_pids"):
			cores = lm.call("list_core_deploy_pids", _current_tag)
		if cores.is_empty() and _current_tag.to_upper() == "GER":
			cores = [710173, 710300]
		var mm: Node = _autoload("MapManager")
		for pid_v in cores:
			var pid := int(pid_v)
			var label := str(pid)
			if mm != null and mm.has_method("get_province"):
				var p = mm.call("get_province", pid)
				if p != null:
					var nm := str(p.name) if "name" in p else ""
					if not nm.is_empty():
						label = "%s (%d)" % [nm, pid]
			_deploy_option.add_item(label)
			_deploy_option.set_item_metadata(_deploy_option.item_count - 1, pid)
		if _deploy_option.item_count > 0:
			_deploy_option.select(0)


func _refresh_symbol_preview() -> void:
	if _preview == null:
		return
	var path := "res://assets/graphics/units/nato/ww2/%s_32.png" % _symbol_id
	if ResourceLoader.exists(path):
		_preview.texture = load(path) as Texture2D
	else:
		_preview.texture = null


func _make_lbl(t: String) -> Label:
	var l := Label.new()
	l.text = t
	return l


func _fill_support_option(opt: OptionButton) -> void:
	if opt == null:
		return
	opt.clear()
	opt.add_item("None")
	opt.set_item_metadata(0, "")
	opt.add_item("Artillery")
	opt.set_item_metadata(1, "artillery")
	opt.add_item("Recon")
	opt.set_item_metadata(2, "recon")
	opt.add_item("Engineers")
	opt.set_item_metadata(3, "engineer")
	opt.add_item("Anti-tank")
	opt.set_item_metadata(4, "anti_tank")
	opt.add_item("Anti-air")
	opt.set_item_metadata(5, "anti_air")
	opt.select(0)


func _mobility_id() -> String:
	if _mobility_option and _mobility_option.item_count > 0:
		return str(_mobility_option.get_item_metadata(_mobility_option.selected))
	return "foot"


func _armor_element_id() -> String:
	var arm := ""
	if _armor_add_option and _armor_add_option.item_count > 0:
		arm = str(_armor_add_option.get_item_metadata(_armor_add_option.selected))
	if arm.is_empty() and "tank" in _symbol_id:
		if "heavy" in _symbol_id:
			return "heavy_tank"
		if "light" in _symbol_id:
			return "light_tank"
		return "medium_tank"
	return arm


func _support_id() -> String:
	var bits: PackedStringArray = PackedStringArray()
	for opt in [_support_option, _support2_option]:
		if opt == null or opt.item_count <= 0:
			continue
		var s := str(opt.get_item_metadata(opt.selected)).strip_edges().to_lower()
		if s.is_empty() or s == "none" or bits.has(s):
			continue
		bits.append(s)
	return ",".join(bits)


func _infantry_bns() -> int:
	if _inf_bn_spin:
		return clampi(int(_inf_bn_spin.value), 1, 6)
	return 3


func _tank_bns() -> int:
	var arm := _armor_element_id()
	if arm.is_empty():
		return 0
	if _tank_bn_spin:
		return clampi(int(_tank_bn_spin.value), 0, 3)
	return 1


func _refresh_for_domain() -> void:
	_selected_modules.clear()
	_doctrine_key = str(DOMAIN_DOCTRINES.get(_domain, "rugged_redundancy"))
	if _base_option:
		_base_option.clear()
		var bases: Array = DOMAIN_BASES.get(_domain, ["default_base"]) as Array
		for b in bases:
			_base_option.add_item(str(b))
		if bases.size() > 0:
			_selected_base = str(bases[0])
		else:
			_selected_base = "default_base"
	if _modules_container:
		for c in _modules_container.get_children():
			c.queue_free()
		var mods: Array = DOMAIN_MODULES.get(_domain, []) as Array
		for mod_id in mods:
			var h := HBoxContainer.new()
			var chk := CheckBox.new()
			var mid := str(mod_id)
			chk.text = mid.replace("_", " ").capitalize()
			chk.toggled.connect(_make_module_toggler(mid))
			h.add_child(chk)
			_modules_container.add_child(h)
	if _doctrine_option:
		for i in range(_doctrine_option.item_count):
			if str(_doctrine_option.get_item_metadata(i)) == _doctrine_key:
				_doctrine_option.select(i)
				break
	if _symbol_option:
		_symbol_option.clear()
		var syms: Array = DOMAIN_SYMBOLS.get(_domain, ["infantry"]) as Array
		for s in syms:
			var sid := str(s)
			_symbol_option.add_item(sid.replace("_", " ").capitalize())
			_symbol_option.set_item_metadata(_symbol_option.item_count - 1, sid)
		if not syms.is_empty():
			_symbol_id = str(syms[0])
			_symbol_option.select(0)
		_refresh_symbol_preview()
	_refresh_title()
	if _mobility_row:
		_mobility_row.visible = _domain == "land"
	if _armor_add_row:
		_armor_add_row.visible = _domain == "land"
	if _support_row:
		_support_row.visible = _domain == "land"
	if _support2_row:
		_support2_row.visible = _domain == "land"
	if _inf_bn_row:
		_inf_bn_row.visible = _domain == "land"
	if _tank_bn_row:
		_tank_bn_row.visible = _domain == "land"
	if _physics_btn:
		_physics_btn.visible = DesignCalculator.p1_readout_visible(
			_domain, OS.get_environment("EOA_AIR_PHYSICS_P1")
		)
	_refresh_organize_options()
	_update_stats()


func _make_module_toggler(mid: String) -> Callable:
	return func(on: bool) -> void:
		if on:
			_selected_modules[mid] = true
		else:
			_selected_modules.erase(mid)
		_update_stats()


func _on_physics_readout_pressed() -> void:
	var scr: GDScript = load("res://scripts/ui/AirPhysicsReadoutPanel.gd") as GDScript
	if scr == null:
		return
	var panel: Window = scr.new() as Window
	if panel == null:
		return
	panel.min_size = Vector2i(600, 480)
	panel.size = Vector2i(600, 480)
	get_tree().root.add_child(panel)
	if panel.has_method("_clamp_to_viewport"):
		panel.call("_clamp_to_viewport")
	if panel.has_method("popup_centered"):
		panel.popup_centered()


func _update_stats() -> void:
	if not _stats_label:
		return
	var n := _selected_modules.size()
	var power := 50 + n * 10
	var mass := 100 - n * 5
	var cost := 200 + n * 30
	var rel := clampf(0.86 + float(n) * 0.02, 0.5, 0.98)
	var text := "Domain: %s\nBase: %s\nDoctrine: %s\nModules: %d selected\n" % [
		_domain, _selected_base, _doctrine_key, n,
	]
	text += "Symbol: %s  Strength: %.0f%%  Org: %.0f%%\n" % [_symbol_id, _strength_v * 100.0, _org_v * 100.0]
	text += "Est. Power: %d  Mass: %d  Cost: %d  Rel: %.0f%%\n" % [power, mass, cost, rel * 100.0]
	var mob := "foot"
	if _mobility_option and _mobility_option.item_count > 0:
		mob = str(_mobility_option.get_item_metadata(_mobility_option.selected))
	var arm := ""
	if _armor_add_option and _armor_add_option.item_count > 0:
		arm = str(_armor_add_option.get_item_metadata(_armor_add_option.selected))
	if "tank" in _symbol_id and arm.is_empty():
		if "heavy" in _symbol_id:
			arm = "heavy_tank"
		elif "light" in _symbol_id:
			arm = "light_tank"
		else:
			arm = "medium_tank"
	var sup := _support_id()
	var inf_n := _infantry_bns()
	var tank_n := _tank_bns()
	var comp: Dictionary = {}
	var lcp: GDScript = load("res://scripts/combat/LandCombatPower.gd") as GDScript
	if lcp != null and lcp.has_method("composition_stats"):
		comp = lcp.call("composition_stats", mob, arm, "infantry", sup, inf_n, tank_n) as Dictionary
	text += "Speed %.1f (slowest) · Armor %.0f%% · Width %.0f · Fuel use %.2f\n" % [
		float(comp.get("speed", 1.0)),
		float(comp.get("armor", 0.0)) * 100.0,
		float(comp.get("width", 2.0)),
		float(comp.get("fuel_use", 0.0)),
	]
	text += "Defense %.1f · Breakthrough %.1f · Hardness %.0f%% · Men %d · %d inf bn · %d tank bn\n" % [
		float(comp.get("defense", 1.0)),
		float(comp.get("breakthrough", 0.0)),
		float(comp.get("hardness", 0.0)) * 100.0,
		int(comp.get("manpower", 3000)),
		inf_n,
		tank_n,
	]
	var toe: Dictionary = {}
	if lcp != null and lcp.has_method("equipment_toe"):
		toe = lcp.call("equipment_toe", comp) as Dictionary
	if not toe.is_empty():
		var bits: PackedStringArray = PackedStringArray()
		var keys: Array = toe.keys()
		keys.sort()
		for k in keys:
			if bits.size() >= 4:
				break
			var short := str(k).replace("_equipment", "").replace("_", " ")
			bits.append("%s %d" % [short, int(toe[k])])
		if not bits.is_empty():
			text += "TOE " + " · ".join(bits) + "\n"
	var existing := _mode_existing != null and _mode_existing.selected == 1
	var n_u := int(_count_spin.value) if _count_spin else 1
	var days := 10 if existing else 14
	text += "Organize: %d unit(s) · %d train days · %s first.\n" % [
		n_u, days, "field" if (_priority_option == null or _priority_option.selected == 0) else "new",
	]
	text += "\nField on map places a selectable chip you can march and assault with once trained."
	_stats_label.text = text


func _on_finalize() -> void:
	if _selected_modules.is_empty():
		var mods: Array = DOMAIN_MODULES.get(_domain, []) as Array
		if mods.size() >= 2:
			_selected_modules[str(mods[0])] = true
			_selected_modules[str(mods[1])] = true
		elif mods.size() == 1:
			_selected_modules[str(mods[0])] = true

	var existing := _mode_existing != null and _mode_existing.selected == 1
	var design_id := "custom_%s_%s_%d" % [_current_tag.to_lower(), _domain, int(Time.get_ticks_msec()) % 100000]
	if existing and _template_option and _template_option.item_count > 0:
		design_id = str(_template_option.get_item_metadata(_template_option.selected))
	var design_data := {
		"id": design_id,
		"design_id": design_id,
		"base_type": _selected_base,
		"modules": _selected_modules.keys(),
		"owner": _current_tag,
		"domain": _domain,
		"doctrine": _doctrine_key,
		"frozen": true,
		"visual_archetype": _symbol_id,
		"strength": _strength_v,
		"organization": _org_v,
		"mobility": _mobility_id(),
		"armor_element": _armor_element_id(),
		"support": _support_id(),
		"infantry_bns": _infantry_bns(),
		"tank_bns": _tank_bns(),
	}

	var reg_ok := existing
	var dm: Node = _autoload("DesignManager")
	if not existing and dm != null and dm.has_method("register_custom_design"):
		var res: Dictionary = dm.call("register_custom_design", _current_tag, design_data) as Dictionary
		reg_ok = bool(res.get("ok", false))
		if reg_ok:
			design_id = str(res.get("design_id", design_id))

	var gd: Node = _autoload("GameData")
	if gd != null and gd.has_method("apply_designer_duties_live"):
		gd.call("apply_designer_duties_live", "register", 1, _domain, _current_tag, design_id)

	var deploy_pid := 710173 if _current_tag.to_upper() == "GER" else -1
	if _deploy_option and _deploy_option.item_count > 0:
		deploy_pid = int(_deploy_option.get_item_metadata(_deploy_option.selected))
	var mm: Node = _autoload("MapManager")
	if deploy_pid <= 0 and mm != null and mm.has_method("get_provinces_by_owner"):
		for pv in mm.call("get_provinces_by_owner", _current_tag):
			var pp = mm.call("get_province", int(pv)) if mm.has_method("get_province") else null
			if pp != null and not bool(pp.is_sea):
				deploy_pid = int(pp.id)
				break

	var count := clampi(int(_count_spin.value) if _count_spin else 1, 1, 8)
	var pri := "field"
	if _priority_option and _priority_option.item_count > 0:
		pri = str(_priority_option.get_item_metadata(_priority_option.selected))
	var plan := {
		"country_tag": _current_tag,
		"mode": "existing" if existing else "new",
		"template_id": design_id,
		"design_id": design_id,
		"count": count,
		"deploy_pid": deploy_pid,
		"priority": pri,
		"domain": _domain,
		"refit_fielded": existing and _refit_check != null and _refit_check.button_pressed,
		"extras": {
			"visual_archetype": _symbol_id,
			"strength": _strength_v,
			"organization": _org_v,
			"force_new": true,
			"mobility": _mobility_id(),
			"armor_element": _armor_element_id(),
			"support": _support_id(),
			"infantry_bns": _infantry_bns(),
			"tank_bns": _tank_bns(),
		},
	}

	var fielded_fid := ""
	var orged: Dictionary = {}
	var lm: Node = _autoload("LeaderManager")
	if dm != null and dm.has_method("enqueue_organize_on_map"):
		orged = dm.call("enqueue_organize_on_map", plan) as Dictionary
	elif lm != null and lm.has_method("enqueue_organize"):
		orged = lm.call("enqueue_organize", plan) as Dictionary
	elif reg_ok and dm != null and dm.has_method("field_design_on_map") and deploy_pid > 0:
		orged = dm.call(
			"field_design_on_map",
			_current_tag, design_id, deploy_pid, _domain,
			{"strength": 0.50, "organization": 0.40, "visual_archetype": _symbol_id, "force_new": true},
		) as Dictionary
	if bool(orged.get("ok", false)):
		var jobs: Array = orged.get("jobs", []) as Array
		if not jobs.is_empty() and jobs[0] is Dictionary:
			fielded_fid = str((jobs[0] as Dictionary).get("formation_id", orged.get("formation_id", "")))
		else:
			fielded_fid = str(orged.get("formation_id", ""))
	var evui: Node = _autoload("LeaderEventUI")
	if evui != null and evui.has_method("show_toast"):
		var suffix := " - registered" if reg_ok else " - saved locally"
		if not fielded_fid.is_empty():
			suffix += " · organizing %d · %d days · click chip when trained" % [
				int(orged.get("count", count)), int(orged.get("train_days", 14)),
			]
		elif str(orged.get("error", "")) == "not_core":
			suffix += " · deploy must be a core province"
		evui.call(
			"show_toast",
			"Design finalized: %s (%s, %d modules)%s" % [design_id, _domain, _selected_modules.size(), suffix],
			5.0,
			true,
		)
	print("[DOMAIN DESIGNER] Finalized %s for %s domain=%s fielded=%s orged=%s" % [
		design_id, _current_tag, _domain, fielded_fid, str(orged.get("ok", false)),
	])
	queue_free()
