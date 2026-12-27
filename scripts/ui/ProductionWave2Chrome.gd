class_name ProductionWave2Chrome
extends RefCounted

## Forge Wave 2 chrome for ProductionAssignmentScreen: tab strip, By Equipment
## grouped cards, Civil Works two-bucket cards, Stockpile / Logistics panel.


static func format_signed_flow(v: float, _digits: int = 1) -> String:
	var n := v
	if absf(n) < 0.05:
		n = 0.0
	if n >= 0.0:
		return "+%.1f" % n
	return "%.1f" % n


static func ensure(screen: ProductionAssignmentScreen) -> void:
	if screen == null:
		return
	var vbox := screen.get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	if vbox == null:
		return
	_ensure_tabs(screen, vbox)
	_ensure_view_toggle(screen, vbox)
	_ensure_stockpile_panel(screen, vbox)


static func apply(screen: ProductionAssignmentScreen) -> void:
	ensure(screen)
	var tab := str(screen.get_meta("wave2_tab", "production"))
	var view := str(screen.get_meta("wave2_view", "equipment"))
	_sync_tab_buttons(screen, tab)
	_sync_view_buttons(screen, view)
	var stock := screen.get_node_or_null("MarginContainer/VBoxContainer/StockpilePanel") as Control
	var main := screen.get_node_or_null("MarginContainer/VBoxContainer/MainArea") as Control
	var filters := screen.get_node_or_null("MarginContainer/VBoxContainer/FilterBar") as Control
	var view_bar := screen.get_node_or_null("MarginContainer/VBoxContainer/ViewToggleBar") as Control
	if tab == "stockpile":
		if stock != null:
			stock.visible = true
			_fill_stockpile(screen, stock)
		if main != null:
			main.visible = false
		if filters != null:
			filters.visible = false
		if view_bar != null:
			view_bar.visible = false
		return
	if stock != null:
		stock.visible = false
	if main != null:
		main.visible = true
	if filters != null:
		filters.visible = view == "province"
	if view_bar != null:
		view_bar.visible = true
	var header := screen.get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/FactoryColumn/HeaderRow"
	) as Control
	if header != null:
		header.visible = view == "province"


static func populate_equipment_list(screen: ProductionAssignmentScreen, list: VBoxContainer) -> void:
	if screen == null or list == null:
		return
	for child in list.get_children():
		child.queue_free()
	_add_civil_works_cards(screen, list)
	if typeof(ProductionManager) == TYPE_NIL:
		return
	var groups: Array = ProductionManager.get_equipment_groups(screen.country_tag)
	if groups.is_empty():
		var empty := Label.new()
		empty.name = "NoEquipmentLinesLabel"
		empty.text = "No active equipment lines. Assign a factory with Change design."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_body_label(empty)
		list.add_child(empty)
		return
	var expanded: Dictionary = screen.get_meta("wave2_expanded", {})
	if not (expanded is Dictionary):
		expanded = {}
	for g in groups:
		list.add_child(_make_group_card(screen, g as Dictionary, expanded))


static func _ensure_tabs(screen: ProductionAssignmentScreen, vbox: VBoxContainer) -> void:
	if vbox.get_node_or_null("ScreenTabBar") != null:
		return
	var bar := HBoxContainer.new()
	bar.name = "ScreenTabBar"
	bar.add_theme_constant_override("separation", 8)
	var prod := Button.new()
	prod.name = "ProductionTabButton"
	prod.text = "Production"
	prod.toggle_mode = true
	prod.button_pressed = true
	prod.pressed.connect(func() -> void:
		screen.set_meta("wave2_tab", "production")
		screen.refresh_screen()
	)
	var stock := Button.new()
	stock.name = "StockpileTabButton"
	stock.text = "Stockpile / Logistics"
	stock.toggle_mode = true
	stock.pressed.connect(func() -> void:
		screen.set_meta("wave2_tab", "stockpile")
		screen.refresh_screen()
	)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(prod)
		RetrowaveTheme.style_secondary_button(stock)
	bar.add_child(prod)
	bar.add_child(stock)
	vbox.add_child(bar)
	vbox.move_child(bar, 0)


static func _ensure_view_toggle(screen: ProductionAssignmentScreen, vbox: VBoxContainer) -> void:
	if vbox.get_node_or_null("ViewToggleBar") != null:
		return
	var bar := HBoxContainer.new()
	bar.name = "ViewToggleBar"
	bar.add_theme_constant_override("separation", 8)
	var by_eq := Button.new()
	by_eq.name = "ByEquipmentButton"
	by_eq.text = "By Equipment"
	by_eq.toggle_mode = true
	by_eq.button_pressed = true
	by_eq.pressed.connect(func() -> void:
		screen.set_meta("wave2_view", "equipment")
		screen.refresh_screen()
	)
	var by_prov := Button.new()
	by_prov.name = "ByProvinceButton"
	by_prov.text = "By Province"
	by_prov.toggle_mode = true
	by_prov.pressed.connect(func() -> void:
		screen.set_meta("wave2_view", "province")
		screen.refresh_screen()
	)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(by_eq)
		RetrowaveTheme.style_secondary_button(by_prov)
	bar.add_child(by_eq)
	bar.add_child(by_prov)
	vbox.add_child(bar)
	var summary := vbox.get_node_or_null("TopSummaryBar")
	var idx := 1
	if summary != null:
		idx = summary.get_index() + 1
	vbox.move_child(bar, idx)


static func _ensure_stockpile_panel(screen: ProductionAssignmentScreen, vbox: VBoxContainer) -> void:
	if vbox.get_node_or_null("StockpilePanel") != null:
		return
	var panel := PanelContainer.new()
	panel.name = "StockpilePanel"
	panel.visible = false
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel_flat(panel)
	var scroll := ScrollContainer.new()
	scroll.name = "StockpileScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if typeof(PanelScroll) != TYPE_NIL:
		PanelScroll.harden(scroll, 160.0)
	var content := VBoxContainer.new()
	content.name = "StockpileContent"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	scroll.add_child(content)
	panel.add_child(scroll)
	vbox.add_child(panel)
	var _unused := screen


static func _sync_tab_buttons(screen: ProductionAssignmentScreen, tab: String) -> void:
	var prod := screen.find_child("ProductionTabButton", true, false) as Button
	var stock := screen.find_child("StockpileTabButton", true, false) as Button
	if prod != null:
		prod.button_pressed = tab != "stockpile"
	if stock != null:
		stock.button_pressed = tab == "stockpile"


static func _sync_view_buttons(screen: ProductionAssignmentScreen, view: String) -> void:
	var eq := screen.find_child("ByEquipmentButton", true, false) as Button
	var prov := screen.find_child("ByProvinceButton", true, false) as Button
	if eq != null:
		eq.button_pressed = view != "province"
	if prov != null:
		prov.button_pressed = view == "province"
	var hint := screen.find_child("ViewToggleHint", true, false) as Label
	if hint != null:
		hint.visible = false
		hint.text = ""
		hint.queue_free()


static func _add_civil_works_cards(screen: ProductionAssignmentScreen, list: VBoxContainer) -> void:
	if typeof(ProductionManager) == TYPE_NIL:
		return
	var snap: Dictionary = ProductionManager.get_civil_works_snapshot(screen.country_tag)
	list.add_child(_make_civil_card(
		screen,
		"CivilWorksConstructionCard",
		str(snap.get("construction_header", "Construction")),
		"Construction speed +10% per General Factory, +50% max. Never shares factories with Repair.",
		int(snap.get("construction", 0)),
		CivilWorksDomain.BUCKET_CONSTRUCTION,
	))
	list.add_child(_make_civil_card(
		screen,
		"CivilWorksRepairCard",
		str(snap.get("repair_header", "Repair")),
		"Repair speed +10% per General Factory, +50% max. Auto-repair shifts factories here while damage exists.",
		int(snap.get("repair", 0)),
		CivilWorksDomain.BUCKET_REPAIR,
	))
	var auto_row := HBoxContainer.new()
	auto_row.name = "AutoRepairRow"
	var auto := CheckBox.new()
	auto.name = "AutoRepairToggle"
	auto.text = "Auto-repair"
	auto.button_pressed = bool(snap.get("auto_repair", false))
	auto.tooltip_text = "When on, Civil Works General Factories shift to Repair while provinces or sites are damaged, then back to Construction."
	auto.toggled.connect(func(on: bool) -> void:
		ProductionManager.set_civil_works_auto_repair(screen.country_tag, on)
		screen.refresh_screen()
	)
	auto_row.add_child(auto)
	list.add_child(auto_row)
	var idle := Label.new()
	idle.name = "IdleSurplusLabel"
	idle.text = str(snap.get("idle_label", CivilWorksDomain.idle_label(int(snap.get("idle", 0)))))
	idle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(idle)
	list.add_child(idle)


static func _make_civil_card(
	screen: ProductionAssignmentScreen,
	node_name: String,
	header: String,
	note: String,
	count: int,
	bucket: String,
) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = node_name
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel_flat(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	var title := Label.new()
	title.name = "CivilHeader"
	title.text = header
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_label(title)
	box.add_child(title)
	var body := Label.new()
	body.text = note
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(body)
		body.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	box.add_child(body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var minus := Button.new()
	minus.name = "GroupMinusButton"
	minus.text = "-"
	minus.custom_minimum_size = Vector2(36, 30)
	minus.disabled = count <= 0
	minus.pressed.connect(func() -> void:
		ProductionManager.unassign_civil_works_factory(screen.country_tag, bucket)
		screen.refresh_screen()
	)
	var plus := Button.new()
	plus.name = "GroupPlusButton"
	plus.text = "+"
	plus.custom_minimum_size = Vector2(36, 30)
	plus.disabled = count >= CivilWorksDomain.BUCKET_CAP
	plus.pressed.connect(func() -> void:
		ProductionManager.assign_civil_works_factory(screen.country_tag, bucket)
		screen.refresh_screen()
	)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(minus)
		RetrowaveTheme.style_primary_button(plus)
	row.add_child(minus)
	row.add_child(plus)
	box.add_child(row)
	return panel


static func _make_group_card(
	screen: ProductionAssignmentScreen,
	group: Dictionary,
	expanded: Dictionary,
) -> PanelContainer:
	var did := str(group.get("design_id", ""))
	var panel := PanelContainer.new()
	panel.name = "EquipmentGroup_%s" % did.replace(".", "_")
	panel.set_meta("design_id", did)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel_flat(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	var title := Label.new()
	title.name = "GroupTitle"
	title.text = "%s  ·  %s" % [
		str(group.get("display_name", did)),
		str(group.get("role", "Equipment")),
	]
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_label(title)
	box.add_child(title)
	var facts := Label.new()
	facts.name = "GroupFacts"
	var noun := str(group.get("unit_noun", "units"))
	if noun == "hulls":
		facts.text = "%d shipyard  ·  %s  ·  Hull 1  ·  1 hull per shipyard  ·  %.0f PP  ·  avg eff %.0f%%" % [
			int(group.get("total_factories", 0)),
			str(group.get("province_breakdown", "")),
			float(group.get("pp_cost", 0.0)),
			float(group.get("avg_efficiency", 0.0)) * 100.0,
		]
	else:
		facts.text = "%d factories  ·  %s  ·  %.1f %s/day  ·  %.0f PP/unit  ·  avg eff %.0f%%" % [
			int(group.get("total_factories", 0)),
			str(group.get("province_breakdown", "")),
			float(group.get("daily_units", 0.0)),
			noun,
			float(group.get("pp_cost", 0.0)),
			float(group.get("avg_efficiency", 0.0)) * 100.0,
		]
	facts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(facts)
	box.add_child(facts)
	var res_v: Variant = group.get("resource_cost", {})
	if res_v is Dictionary and not (res_v as Dictionary).is_empty():
		var res: Dictionary = res_v
		var bits: PackedStringArray = PackedStringArray()
		for k in res.keys():
			bits.append("%s %.2f/day" % [str(k).capitalize(), float(res[k])])
		var res_l := Label.new()
		res_l.name = "GroupResources"
		res_l.text = "Resources: %s" % ", ".join(bits)
		res_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_body_label(res_l)
			res_l.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		box.add_child(res_l)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var minus := Button.new()
	minus.name = "GroupMinusButton"
	minus.text = "-"
	minus.custom_minimum_size = Vector2(36, 30)
	minus.tooltip_text = "Unassign one factory from this line."
	minus.pressed.connect(func() -> void:
		ProductionManager.unassign_one_factory_from_design(screen.country_tag, did)
		screen.refresh_screen()
	)
	var plus := Button.new()
	plus.name = "GroupPlusButton"
	plus.text = "+"
	plus.custom_minimum_size = Vector2(36, 30)
	plus.tooltip_text = "Assign the best idle compatible factory. Shipyards: 1 hull per yard."
	plus.pressed.connect(func() -> void:
		ProductionManager.assign_best_factory_to_design(screen.country_tag, did)
		screen.refresh_screen()
	)
	var expand := Button.new()
	expand.name = "GroupExpandButton"
	var is_open := bool(expanded.get(did, false))
	expand.text = "Hide factories" if is_open else "Expand"
	expand.custom_minimum_size = Vector2(140, 30)
	expand.pressed.connect(func() -> void:
		var bag: Dictionary = screen.get_meta("wave2_expanded", {})
		if not (bag is Dictionary):
			bag = {}
		bag[did] = not bool(bag.get(did, false))
		screen.set_meta("wave2_expanded", bag)
		screen.refresh_screen()
	)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(minus)
		RetrowaveTheme.style_primary_button(plus)
		RetrowaveTheme.style_secondary_button(expand)
	row.add_child(minus)
	row.add_child(plus)
	row.add_child(expand)
	box.add_child(row)
	if is_open:
		var micro := VBoxContainer.new()
		micro.name = "GroupMicro"
		micro.add_theme_constant_override("separation", 4)
		for f in group.get("factories", []):
			if f is Dictionary:
				micro.add_child(_micro_row(f as Dictionary))
		box.add_child(micro)
	return panel


static func _micro_row(summary: Dictionary) -> Label:
	var lab := Label.new()
	lab.text = "%s  ·  %s  ·  %s" % [
		str(summary.get("province_id", "")),
		str(summary.get("output_label", "")),
		"eff %.0f%%" % (float(summary.get("efficiency", 0.0)) * 100.0),
	]
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(lab)
	return lab


static func _fill_stockpile(screen: ProductionAssignmentScreen, panel: Control) -> void:
	var content := panel.find_child("StockpileContent", true, false) as VBoxContainer
	if content == null:
		return
	for child in content.get_children():
		child.queue_free()
	if typeof(ProductionManager) == TYPE_NIL:
		return
	var snap: Dictionary = ProductionManager.get_logistics_snapshot(screen.country_tag)
	var eq_title := Label.new()
	eq_title.name = "EquipmentReservesTitle"
	eq_title.text = "Equipment Reserves"
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_label(eq_title)
	content.add_child(eq_title)
	var eq_list := VBoxContainer.new()
	eq_list.name = "EquipmentReservesList"
	eq_list.add_theme_constant_override("separation", 4)
	content.add_child(eq_list)
	var equipment_v: Variant = snap.get("equipment", [])
	var equipment: Array = equipment_v as Array if equipment_v is Array else []
	if equipment.is_empty():
		var none := Label.new()
		none.text = "No equipment stockpile yet."
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_body_label(none)
		eq_list.add_child(none)
	for row_v in equipment:
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v
		var lab := Label.new()
		var net := float(row.get("net", 0.0))
		var net_s := format_signed_flow(net)
		lab.text = "%s  ·  stock %d  ·  produced %.1f/day  ·  need %.1f/day  ·  net %s" % [
			str(row.get("display_name", row.get("design_id", ""))),
			int(row.get("stockpile", 0)),
			float(row.get("daily_produced", 0.0)),
			float(row.get("daily_demand", 0.0)),
			net_s,
		]
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_body_label(lab)
			if net < -0.01:
				lab.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
			elif net > 0.01:
				lab.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
		eq_list.add_child(lab)
	var raw_title := Label.new()
	raw_title.name = "RawMaterialsTitle"
	raw_title.text = "Raw Materials & Daily Flow"
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_label(raw_title)
	content.add_child(raw_title)
	var raw_list := VBoxContainer.new()
	raw_list.name = "RawMaterialsList"
	raw_list.add_theme_constant_override("separation", 4)
	content.add_child(raw_list)
	var raw_v: Variant = snap.get("raw_materials", [])
	var raw_rows: Array = raw_v as Array if raw_v is Array else []
	for row_v2 in raw_rows:
		if not (row_v2 is Dictionary):
			continue
		var rr: Dictionary = row_v2
		var rl := Label.new()
		var rnet := float(rr.get("net", 0.0))
		rl.text = "%s  ·  stock %.0f  ·  %s/day  ·  −%.1f/day  ·  net %s  ·  %s" % [
			str(rr.get("name", "")),
			float(rr.get("stockpile", 0.0)),
			format_signed_flow(float(rr.get("daily_production", 0.0))),
			float(rr.get("daily_consumption", 0.0)),
			format_signed_flow(rnet),
			str(rr.get("note", "")),
		]
		rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_body_label(rl)
			if rnet < -0.01:
				rl.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
		raw_list.add_child(rl)
