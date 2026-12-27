# scripts/ui/ProvinceConstructionPanel.gd
## Province Info construction controls: infra, airfield, factory, port.
class_name ProvinceConstructionPanel
extends VBoxContainer

const _Domain := preload("res://scripts/map/ProvinceConstructionDomain.gd")
const _Readability := preload("res://scripts/ui/ProvinceConstructionReadability.gd")

var _pid: int = -1
var _status: Label
var _rows_host: VBoxContainer


func _ready() -> void:
	name = "ProvinceConstruction"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_chrome()
	if typeof(MapManager) != TYPE_NIL and MapManager.has_signal("province_selected"):
		if not MapManager.province_selected.is_connected(_on_province_selected):
			MapManager.province_selected.connect(_on_province_selected)
	if typeof(InfrastructureDevelopmentManager) != TYPE_NIL:
		if InfrastructureDevelopmentManager.has_signal("project_started") and not InfrastructureDevelopmentManager.project_started.is_connected(_on_project_ping):
			InfrastructureDevelopmentManager.project_started.connect(_on_project_ping)
		if InfrastructureDevelopmentManager.has_signal("project_completed") and not InfrastructureDevelopmentManager.project_completed.is_connected(_on_project_done):
			InfrastructureDevelopmentManager.project_completed.connect(_on_project_done)
		if InfrastructureDevelopmentManager.has_signal("project_progress_updated") and not InfrastructureDevelopmentManager.project_progress_updated.is_connected(_on_project_progress):
			InfrastructureDevelopmentManager.project_progress_updated.connect(_on_project_progress)


func bind_province(pid: int) -> void:
	var changed := pid != _pid
	_pid = pid
	if changed:
		_reset_parent_scroll()
	refresh()


func _reset_parent_scroll() -> void:
	var n: Node = get_parent()
	while n != null:
		if n is ScrollContainer:
			(n as ScrollContainer).scroll_vertical = 0
			(n as ScrollContainer).scroll_horizontal = 0
			return
		n = n.get_parent()


func _on_province_selected(pid: int) -> void:
	bind_province(pid)


func _on_project_ping(_proj: Variant = null) -> void:
	call_deferred("refresh")


func _on_project_done(_pid: int = -1, _level: int = 0, _axis: String = "", _proj: Variant = null) -> void:
	call_deferred("refresh")


func _on_project_progress(_pid: int = -1, _proj: Variant = null, _delta: float = 0.0) -> void:
	call_deferred("refresh")


func _build_chrome() -> void:
	var hdr := Label.new()
	hdr.name = "PlayerActionsHeader"
	hdr.text = ProvincePanelLayout.PLAYER_ACTIONS_HEADER
	hdr.add_theme_font_size_override("font_size", 15)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		hdr.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	add_child(hdr)
	var rule := ColorRect.new()
	rule.name = "PlayerActionsRule"
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = Color("#33e6ff") if typeof(RetrowaveTheme) == TYPE_NIL else RetrowaveTheme.CYAN
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rule)
	_status = Label.new()
	_status.name = "ConstructionStatus"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", _secondary_px(14))
	if typeof(RetrowaveTheme) != TYPE_NIL:
		_status.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	add_child(_status)
	_rows_host = VBoxContainer.new()
	_rows_host.name = "ConstructionRows"
	_rows_host.add_theme_constant_override("separation", 4)
	add_child(_rows_host)


func refresh() -> void:
	if _rows_host == null:
		return
	_Readability.hide_hover_tooltip(get_tree())
	_clear_rows_now()
	var province: Province = null
	if _pid > 0 and typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		province = MapManager.get_province(_pid)
	if province == null or _Domain.is_unowned_or_sea(province):
		_status.text = "Select a land province you control to build."
		visible = false
		return
	visible = true
	var rows: Array[Dictionary] = _Domain.build_rows(province)
	var owned := _Domain.is_player_owned(province)
	_status.text = "Level · cost · queue for this province." if owned else "You do not control this province."
	var player := _Domain.player_tag()
	var landlocked := not _Domain.can_build_port_here(province)
	for row in rows:
		var kind := str(row.get("kind", ""))
		if kind == "infrastructure":
			row = InvestStabilityGate.repair_infra_row(row, player, _pid)
		if kind == "port" and landlocked and str(row.get("level_text", "")) == "None":
			continue
		if kind == "factory":
			var fac := int(province.factories) if province != null else 0
			if fac > 0 and str(row.get("level_text", "")) == "None":
				row["level_text"] = str(fac)
		if not owned:
			# Live IDM reason is "Not your province — Infra: 4 · Dev: 2 (Dev cap)",
			# not the exact "Not your province" string. Never render the player
			# infrastructure invest row on foreign land.
			if kind == "infrastructure":
				continue
			if "Not your province" in str(row.get("reason", "")):
				continue
		_rows_host.add_child(_make_row(province, row))


func _clear_rows_now() -> void:
	if _rows_host == null:
		return
	var kids: Array[Node] = _rows_host.get_children()
	for child in kids:
		_rows_host.remove_child(child)
		child.queue_free()


func _make_row(province: Province, row: Dictionary) -> Control:
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 2)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var info := Label.new()
	var bits: PackedStringArray = []
	bits.append(str(row.get("label", "")))
	bits.append(str(row.get("level_text", "")))
	if str(row.get("cost_text", "")) != "":
		bits.append(str(row.get("cost_text", "")))
	if str(row.get("eta_text", "")) != "":
		bits.append(str(row.get("eta_text", "")))
	info.text = " · ".join(bits)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.clip_text = false
	info.mouse_filter = Control.MOUSE_FILTER_PASS
	info.add_theme_font_size_override("font_size", _secondary_px(14))
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(info)
	var reason := str(row.get("reason", ""))
	if reason.is_empty():
		reason = str(row.get("disabled_tooltip", ""))
	if reason != "" and not bool(row.get("enabled", false)):
		info.tooltip_text = reason
	box.add_child(info)
	var btn := Button.new()
	btn.text = str(row.get("button_text", "Build"))
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.custom_minimum_size = Vector2(88, 26)
	var owned := bool(row.get("owned", true))
	btn.disabled = not bool(row.get("enabled", false))
	btn.visible = owned
	if btn.disabled:
		btn.tooltip_text = ""
	else:
		btn.tooltip_text = reason if reason != "" else str(row.get("name", btn.text))
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(btn)
	var kind := str(row.get("kind", ""))
	btn.pressed.connect(func() -> void:
		_on_build_pressed(province, kind)
	)
	if owned:
		if btn.disabled and reason != "":
			box.add_child(_Readability.wrap_disabled_button(btn, reason))
		else:
			box.add_child(btn)
	wrap.add_child(box)
	if not bool(row.get("enabled", false)) and reason != "" and reason != "Not your province":
		var why := Label.new()
		why.name = "UnaffordableReason"
		why.text = reason
		why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		why.clip_text = false
		why.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		why.add_theme_font_size_override("font_size", _secondary_px(13))
		why.add_theme_color_override("font_color", Color("#F26B6B"))
		why.tooltip_text = reason
		why.mouse_filter = Control.MOUSE_FILTER_PASS
		wrap.add_child(why)
	if bool(row.get("under_construction", false)):
		var pct := int(row.get("progress_pct", 0))
		var eta_days := int(row.get("eta_days", 0))
		var uc := Label.new()
		uc.name = "UnderConstructionEta"
		uc.text = "Under Construction · %d%% · %dd remaining" % [pct, eta_days]
		uc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		uc.add_theme_font_size_override("font_size", _secondary_px(13))
		if typeof(RetrowaveTheme) != TYPE_NIL:
			uc.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		wrap.add_child(uc)
		var bar := ProgressBar.new()
		bar.name = "UnderConstructionBar"
		bar.min_value = 0
		bar.max_value = 100
		bar.value = clampf(float(pct), 0.0, 100.0)
		bar.show_percentage = true
		bar.custom_minimum_size = Vector2(0, 14)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.tooltip_text = uc.text
		wrap.add_child(bar)
	return wrap


func _secondary_px(base: int) -> int:
	if typeof(UiTextScale) != TYPE_NIL:
		return UiTextScale.secondary_px(base)
	return maxi(14, base)


func _on_build_pressed(province: Province, kind: String) -> void:
	if province == null:
		return
	var rows: Array[Dictionary] = _Domain.build_rows(province)
	var chosen: Dictionary = {}
	for row in rows:
		if str(row.get("kind", "")) == kind:
			chosen = row
			break
	var res: Dictionary = {}
	if kind == "infrastructure":
		res = InvestStabilityGate.try_start_infrastructure(int(province.id), _Domain.player_tag())
		if not bool(res.get("ok", res.get("success", false))):
			res = _Domain.start_row(province, chosen)
	else:
		res = _Domain.start_row(province, chosen)
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
		if bool(res.get("ok", false)):
			LeaderEventUI.show_toast(str(res.get("reason", "Construction queued")), 3.5)
		else:
			LeaderEventUI.show_toast(str(res.get("reason", "Cannot build")), 3.0, true)
	refresh()
