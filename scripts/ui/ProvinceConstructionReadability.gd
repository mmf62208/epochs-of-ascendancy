# scripts/ui/ProvinceConstructionReadability.gd
## Bump the Province panel "Available Constructions" green middle bonus column
## without editing MapRenderer.gd. Also injects Port/factory rows when a Special
## Site already exists (MapRenderer hides the native list in that case).
class_name ProvinceConstructionReadability
extends RefCounted

const BONUS_NAME := "ConstructionBonusLabel"
const CONTAINER_NAME := "SpecialSitesContainer"
const INJECT_HOST := "HudMountAvailableConstructions"
const DISABLED_HOST := "DisabledTooltipHost"
const DISABLED_CATCHER := "DisabledHoverCatcher"
const REASON_META := "eoa_hover_reason"
const HOVER_BOUND_META := "eoa_hover_bound"

static var _syncing: bool = false
static var last_province_id: int = -1
static var _injected_sig: String = ""
static var _domain_cached: GDScript = null
static var _hover_script: GDScript = null


static func polish_from(origin: Node) -> void:
	if origin == null or not origin.is_inside_tree():
		return
	polish_in_tree(origin.get_tree())


static func polish_in_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var container := tree.root.find_child(CONTAINER_NAME, true, false)
	if container != null:
		polish_container(container)
	var extra: Array[Node] = tree.root.find_children(CONTAINER_NAME, "", true, false)
	for n in extra:
		if n != container:
			polish_container(n)
	_polish_invest_unaffordable(tree.root)
	_polish_disabled_action_buttons(tree.root)
	_bind_info_scroll_hide(tree.root)
	# Live 0.12s tick used to re-show Roma's "Infrastructure exceeds development"
	# on Tyrrhenian Sea / Hildesheim. Inspector polish must win this race.
	ProvinceInspectorPolish.apply_from_tree(tree)


static func polish_for_province(tree: SceneTree, province_id: int) -> void:
	if last_province_id != province_id:
		_injected_sig = ""
		hide_hover_tooltip(tree)
	last_province_id = province_id
	polish_in_tree(tree)


static func hide_hover_tooltip(tree: SceneTree = null) -> void:
	var scr := _hover_panel_script()
	if scr == null:
		return
	var loop: SceneTree = tree
	if loop == null:
		loop = Engine.get_main_loop() as SceneTree
	scr.call("hide_in_tree", loop)


static func _hover_panel_script() -> GDScript:
	if _hover_script == null:
		_hover_script = load("res://scripts/ui/HoverTooltipPanel.gd") as GDScript
	return _hover_script


static func _autoload_node(node_name: String) -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	return loop.root.get_node_or_null(node_name)


static func _invest_status_belongs_to_other_province(origin: Node) -> bool:
	var tree: SceneTree = null
	if origin != null:
		tree = origin.get_tree()
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	var pid := last_province_id
	var province := ProvinceInspectorPolish.resolve_province(tree, pid)
	if province == null:
		var status: Label = null
		if origin != null:
			status = origin.find_child("LabelInvestStatus", true, false) as Label
		if status != null:
			var low := str(status.text).strip_edges().to_lower()
			if "exceeds development" in low or "not your province" in low:
				return true
		return false
	if ProvinceInspectorPolish.is_sea_province(province):
		return true
	var player := ""
	var lm := _autoload_node("LeaderManager")
	if lm != null and lm.has_method("get_player_country_tag"):
		player = str(lm.call("get_player_country_tag"))
	return not ProvinceInspectorPolish.is_player_owned(province, player)


static func _domain_script() -> GDScript:
	if _domain_cached == null:
		_domain_cached = load("res://scripts/map/ProvinceConstructionDomain.gd") as GDScript
	return _domain_cached


static func wrap_disabled_button(btn: Button, reason: String) -> Control:
	var why := reason.strip_edges()
	if why.is_empty():
		why = "Unavailable"
	var host := MarginContainer.new()
	host.name = DISABLED_HOST
	# Catcher (not native tooltip_text) is the live hover target: Godot 4 disabled
	# Buttons inside ScrollContainer never dispatch _gui_show_tooltip.
	# PASS so wheel reaches InfoScroll (STOP ate BUTTON_WHEEL_UP).
	host.mouse_filter = Control.MOUSE_FILTER_PASS
	host.tooltip_text = ""
	host.focus_mode = Control.FOCUS_NONE
	host.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var min_sz := btn.custom_minimum_size
	if min_sz.x < 1.0:
		min_sz.x = 88.0
	if min_sz.y < 1.0:
		min_sz.y = 26.0
	btn.custom_minimum_size = min_sz
	btn.tooltip_text = ""
	btn.disabled = true
	btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.focus_mode = Control.FOCUS_NONE
	host.add_child(btn)
	var catcher := ColorRect.new()
	catcher.name = DISABLED_CATCHER
	catcher.color = Color(0.0, 0.0, 0.0, 0.0)
	catcher.mouse_filter = Control.MOUSE_FILTER_PASS
	catcher.custom_minimum_size = min_sz
	catcher.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	catcher.size_flags_vertical = Control.SIZE_EXPAND_FILL
	catcher.tooltip_text = ""
	host.add_child(catcher)
	_bind_disabled_hover(host, why)
	_bind_disabled_hover(catcher, why)
	_bind_disabled_hover(btn, why)
	return host


static func mouse_hit_tooltip_text(from: Control) -> String:
	if from == null:
		return ""
	var hit := _topmost_stop_control(from)
	if hit == null:
		hit = from
	var meta := str(hit.get_meta(REASON_META, "")).strip_edges()
	if not meta.is_empty():
		return meta
	return str(hit.tooltip_text).strip_edges()


static func _topmost_stop_control(n: Control) -> Control:
	if n == null:
		return null
	var kids := n.get_children()
	var i := kids.size() - 1
	while i >= 0:
		var child := kids[i] as Control
		i -= 1
		if child == null or not child.visible:
			continue
		if child.mouse_filter == Control.MOUSE_FILTER_IGNORE:
			var nested := _topmost_stop_control(child)
			if nested != null:
				return nested
			continue
		var deeper := _topmost_stop_control(child)
		if deeper != null:
			return deeper
		return child
	if n.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return null
	return n


static func _is_placeholder_reason(reason: String) -> bool:
	var s := reason.strip_edges()
	return s.is_empty() or s == "Unavailable"


static func _kept_reason_meta(n: Node) -> String:
	if n == null:
		return ""
	var kept := str(n.get_meta(REASON_META, "")).strip_edges()
	if _is_placeholder_reason(kept):
		return ""
	return kept


static func _row_parent_for_disabled(b: Button) -> Node:
	var p := b.get_parent()
	if p != null and str(p.name) == DISABLED_HOST:
		return p.get_parent()
	return p


## Pass-1 wrap clears `b.tooltip_text`. Later `polish_in_tree()` must not treat
## that empty string as "no reason" and clobber REASON_META with "Unavailable".
## Fresh non-empty tooltip / UnaffordableReason on the real row wins.
static func _resolve_disabled_action_reason(b: Button) -> String:
	var fresh := str(b.tooltip_text).strip_edges()
	var row := _row_parent_for_disabled(b)
	if fresh.is_empty() and row != null:
		var why_lab := row.find_child("UnaffordableReason", true, false) as Label
		if why_lab != null:
			fresh = str(why_lab.text).strip_edges()
		if fresh.is_empty():
			fresh = str(row.get("tooltip_text")).strip_edges()
	if not _is_placeholder_reason(fresh):
		return fresh
	var kept := _kept_reason_meta(b)
	if kept.is_empty():
		var host := b.get_parent()
		if host != null and str(host.name) == DISABLED_HOST:
			kept = _kept_reason_meta(host)
			if kept.is_empty():
				kept = _kept_reason_meta(host.get_node_or_null(DISABLED_CATCHER))
	if not kept.is_empty():
		return kept
	if not fresh.is_empty():
		return fresh
	return "Unavailable"


static func _bind_disabled_hover(ctrl: Control, reason: String) -> void:
	if ctrl == null:
		return
	var why := reason.strip_edges()
	var kept := _kept_reason_meta(ctrl)
	if _is_placeholder_reason(why) and not kept.is_empty():
		why = kept
	if why.is_empty():
		why = "Unavailable"
	ctrl.set_meta(REASON_META, why)
	if bool(ctrl.get_meta(HOVER_BOUND_META, false)):
		return
	ctrl.mouse_entered.connect(_on_disabled_hover_entered.bind(ctrl))
	ctrl.mouse_exited.connect(_on_disabled_hover_exited)
	if not ctrl.tree_exiting.is_connected(_on_disabled_hover_exited):
		ctrl.tree_exiting.connect(_on_disabled_hover_exited)
	ctrl.set_meta(HOVER_BOUND_META, true)


static func _on_disabled_hover_entered(ctrl: Control) -> void:
	if ctrl == null or not is_instance_valid(ctrl):
		return
	var why := str(ctrl.get_meta(REASON_META, "")).strip_edges()
	if why.is_empty():
		why = str(ctrl.tooltip_text).strip_edges()
	if why.is_empty():
		return
	var tree := ctrl.get_tree()
	var scr := _hover_panel_script()
	if scr == null or tree == null:
		return
	var panel: Variant = scr.call("ensure", tree)
	if panel != null and panel.has_method("show_for"):
		panel.call("show_for", ctrl, why)


static func _on_disabled_hover_exited() -> void:
	hide_hover_tooltip()


static func _bind_info_scroll_hide(origin: Node) -> void:
	if origin == null:
		return
	var found := origin.find_child("InfoScroll", true, false)
	if not (found is ScrollContainer):
		return
	var sc := found as ScrollContainer
	if not sc.gui_input.is_connected(_on_info_scroll_gui):
		sc.gui_input.connect(_on_info_scroll_gui)
	var bar := sc.get_v_scroll_bar()
	if bar != null and not bar.value_changed.is_connected(_on_info_scroll_moved):
		bar.value_changed.connect(_on_info_scroll_moved)
	var hbar := sc.get_h_scroll_bar()
	if hbar != null and not hbar.value_changed.is_connected(_on_info_scroll_moved):
		hbar.value_changed.connect(_on_info_scroll_moved)


static func _on_info_scroll_gui(_event: InputEvent) -> void:
	if _event is InputEventMouseButton:
		var mb := _event as InputEventMouseButton
		if mb.pressed and (
			mb.button_index == MOUSE_BUTTON_WHEEL_UP
			or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN
			or mb.button_index == MOUSE_BUTTON_WHEEL_LEFT
			or mb.button_index == MOUSE_BUTTON_WHEEL_RIGHT
		):
			hide_hover_tooltip()
	elif _event is InputEventPanGesture:
		hide_hover_tooltip()


static func _on_info_scroll_moved(_value: float) -> void:
	hide_hover_tooltip()


static func _polish_invest_unaffordable(origin: Node) -> void:
	if origin == null:
		return
	var btn := origin.find_child("BtnInvestInfrastructure", true, false) as Button
	var status := origin.find_child("LabelInvestStatus", true, false) as Label
	if btn == null:
		return
	if _invest_status_belongs_to_other_province(origin):
		if status != null:
			status.text = ""
			status.tooltip_text = ""
			status.visible = false
		return
	var tip := str(btn.tooltip_text).strip_edges()
	if tip.is_empty() and status != null:
		tip = str(status.text).strip_edges()
	if tip.is_empty():
		tip = _kept_reason_meta(btn)
	var player := ""
	var lm := _autoload_node("LeaderManager")
	if lm != null and lm.has_method("get_player_country_tag"):
		player = str(lm.call("get_player_country_tag"))
	if btn.disabled and InvestStabilityGate.is_false_stability_block(tip, player):
		var pid := last_province_id
		btn.disabled = false
		btn.tooltip_text = ""
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		if not bool(btn.get_meta("eoa_stability_invest_wired", false)):
			btn.set_meta("eoa_stability_invest_wired", true)
			btn.pressed.connect(func() -> void:
				InvestStabilityGate.try_start_infrastructure(pid, player)
			)
		if status != null:
			status.visible = false
		return
	if not btn.disabled:
		return
	if _is_placeholder_reason(tip):
		var kept := _kept_reason_meta(btn)
		if kept.is_empty():
			var host := btn.get_parent()
			if host != null and str(host.name) == DISABLED_HOST:
				kept = _kept_reason_meta(host)
				if kept.is_empty():
					kept = _kept_reason_meta(host.get_node_or_null(DISABLED_CATCHER))
		if not kept.is_empty():
			tip = kept
		elif tip.is_empty():
			tip = "Cannot invest here."
	if status != null:
		status.text = tip
		status.visible = true
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.clip_text = false
		status.add_theme_color_override("font_color", Color("#F26B6B"))
		status.tooltip_text = tip
		status.mouse_filter = Control.MOUSE_FILTER_PASS
	_ensure_disabled_wrap(btn, tip)


static func _polish_disabled_action_buttons(origin: Node) -> void:
	if origin == null:
		return
	var roots: Array[Node] = []
	var info := origin.find_child("InfoPanel", true, false)
	if info != null:
		roots.append(info)
	var cons := origin.find_child("ProvinceConstruction", true, false)
	if cons != null and cons != info:
		roots.append(cons)
	var sites := origin.find_child(CONTAINER_NAME, true, false)
	if sites != null:
		roots.append(sites)
	for r in roots:
		_wrap_disabled_actions_in(r)


static func _wrap_disabled_actions_in(n: Node) -> void:
	if n == null:
		return
	if n is Button:
		var b := n as Button
		if not b.disabled:
			return
		var t := str(b.text)
		if not (
			"Build" in t
			or "Busy" in t
			or "Invest" in t
			or "Upgrade" in t
			or "Queued" in t
		):
			return
		var reason := _resolve_disabled_action_reason(b)
		b.tooltip_text = ""
		_ensure_disabled_wrap(b, reason)
		return
	for child in n.get_children():
		_wrap_disabled_actions_in(child)


static func _ensure_disabled_wrap(btn: Button, reason: String) -> void:
	if btn == null or not btn.disabled:
		return
	var parent := btn.get_parent()
	if parent == null:
		return
	if str(parent.name) == DISABLED_HOST and parent is Control:
		var host := parent as Control
		var why := reason.strip_edges()
		if _is_placeholder_reason(why):
			var kept := _kept_reason_meta(host)
			if kept.is_empty():
				kept = _kept_reason_meta(btn)
			if kept.is_empty():
				var existing_catcher := host.get_node_or_null(DISABLED_CATCHER)
				kept = _kept_reason_meta(existing_catcher)
			if not kept.is_empty():
				why = kept
		if why.is_empty():
			why = "Unavailable"
		host.tooltip_text = ""
		host.mouse_filter = Control.MOUSE_FILTER_PASS
		btn.tooltip_text = ""
		btn.disabled = true
		btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bind_disabled_hover(host, why)
		_bind_disabled_hover(btn, why)
		var catcher := host.get_node_or_null(DISABLED_CATCHER) as Control
		if catcher != null:
			catcher.tooltip_text = ""
			catcher.mouse_filter = Control.MOUSE_FILTER_PASS
			_bind_disabled_hover(catcher, why)
		return
	var idx := btn.get_index()
	parent.remove_child(btn)
	var host := wrap_disabled_button(btn, reason)
	parent.add_child(host)
	parent.move_child(host, idx)


static func polish_container(container: Node) -> void:
	if container == null or not is_instance_valid(container):
		return
	if _syncing:
		return
	_syncing = true
	for child in container.get_children():
		if child is Label:
			var lab := child as Label
			if "Available Constructions" in lab.text:
				_style_header(lab)
		elif child is HBoxContainer:
			_polish_row(child as HBoxContainer)
	_sync_available_constructions(container)
	_syncing = false


static func _resolve_province() -> Object:
	var mm := _autoload_node("MapManager")
	if mm == null or not mm.has_method("get_province"):
		return null
	var pid := last_province_id
	if pid <= 0:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.root != null:
			var mr: Node = tree.get_first_node_in_group("map_renderer")
			if mr == null:
				mr = tree.root.find_child("MapRenderer", true, false)
			if mr != null and "selected_province_id" in mr:
				pid = int(mr.get("selected_province_id"))
	if pid <= 0:
		return null
	return mm.call("get_province", pid)


static func _sync_available_constructions(container: Node) -> void:
	var domain := _domain_script()
	if domain == null:
		return
	var province := _resolve_province()
	_hide_native_available_constructions(container)
	var host := container.get_node_or_null(INJECT_HOST) as VBoxContainer
	if not bool(domain.call("should_show_available_constructions", province)):
		_injected_sig = ""
		if host != null:
			host.visible = false
		_hide_active_build_buttons(container)
		return
	var ids_v: Variant = domain.call("available_construction_ids", province)
	var ids: Array = ids_v as Array if ids_v is Array else []
	var player_gate := str(domain.call("player_tag"))
	ids = SpecialSiteEraGate.filter_ids(ids, province, player_gate)
	var pid := 0
	if province != null:
		pid = int(province.get("id"))
	var sig_parts: PackedStringArray = PackedStringArray()
	for sid in ids:
		sig_parts.append(str(sid))
	var sig := "%d:%s" % [pid, ",".join(sig_parts)]
	if host != null and host.visible and host.get_child_count() > 0 and sig == _injected_sig:
		return
	_injected_sig = sig
	if host == null:
		host = VBoxContainer.new()
		host.name = INJECT_HOST
		host.add_theme_constant_override("separation", 4)
		container.add_child(host)
	host.visible = true
	for child in host.get_children():
		child.queue_free()
	var hdr := Label.new()
	hdr.name = "InjectedAvailableHeader"
	hdr.text = "Available Constructions"
	_style_header(hdr)
	host.add_child(hdr)
	if ids.is_empty():
		var empty := Label.new()
		empty.text = "No additional constructions available."
		_style_secondary(empty)
		host.add_child(empty)
		return
	var player := str(domain.call("player_tag"))
	var owned := bool(domain.call("is_player_owned", province, player))
	for sid in ids:
		host.add_child(_make_available_row(province, str(sid), owned, player))


static func _make_available_row(province: Object, site_id: String, owned: bool, player: String) -> Control:
	var domain := _domain_script()
	var def: Dictionary = {}
	if domain != null:
		def = domain.call("site_definition", site_id) as Dictionary
	var nm := str(def.get("name", site_id)).strip_edges()
	if nm.is_empty():
		nm = site_id
	var cost := 0
	if domain != null:
		cost = int(domain.call("site_mandate_cost_from_def", def))
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var info := Label.new()
	info.text = nm if cost <= 0 else "%s (%d Mandate)" % [nm, cost]
	_style_secondary(info)
	box.add_child(info)
	var btn := Button.new()
	btn.text = "Build"
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(88, 26)
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	var reason := ""
	var can := owned and not site_id.is_empty()
	if not owned:
		reason = "Not your province"
		can = false
	elif cost > 0:
		var have := 0
		var gd := _autoload_node("GameData")
		if gd != null and gd.has_method("get_mandate"):
			have = int(gd.call("get_mandate", player))
		if cost > have:
			reason = str(domain.call("format_need_mandate", cost, have)) if domain != null else "Need %d Mandate (have %d)" % [cost, have]
			can = false
	btn.disabled = not can
	btn.visible = owned
	if btn.disabled:
		btn.tooltip_text = ""
	else:
		btn.tooltip_text = reason if reason != "" else "Build %s" % nm
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(btn)
	var captured_id := site_id
	btn.pressed.connect(func() -> void:
		_start_injected_site(province, captured_id)
	)
	if owned:
		if btn.disabled and reason != "":
			box.add_child(wrap_disabled_button(btn, reason))
			var why := Label.new()
			why.name = "UnaffordableReason"
			why.text = reason
			why.tooltip_text = reason
			why.mouse_filter = Control.MOUSE_FILTER_PASS
			why.add_theme_color_override("font_color", Color("#F26B6B"))
			why.add_theme_font_size_override("font_size", 13)
			var wrap := VBoxContainer.new()
			wrap.add_theme_constant_override("separation", 2)
			wrap.add_child(box)
			wrap.add_child(why)
			return wrap
		box.add_child(btn)
	return box


static func _start_injected_site(province: Object, site_id: String) -> void:
	if province == null or site_id.is_empty():
		return
	var domain := _domain_script()
	if domain == null:
		return
	var def: Dictionary = domain.call("site_definition", site_id) as Dictionary
	var row := {
		"kind": "special_site",
		"site_id": site_id,
		"cost_mandate": int(domain.call("site_mandate_cost_from_def", def)),
	}
	var res: Dictionary = domain.call("start_row", province, row) as Dictionary
	var leui := _autoload_node("LeaderEventUI")
	if leui != null and leui.has_method("show_toast"):
		if bool(res.get("ok", false)):
			leui.call("show_toast", str(res.get("reason", "Construction queued")), 3.5)
		else:
			leui.call("show_toast", str(res.get("reason", "Cannot build")), 3.0, true)


static func _hide_native_available_constructions(container: Node) -> void:
	var hiding := false
	for child in container.get_children():
		if str(child.name) == INJECT_HOST:
			hiding = false
			continue
		if child is Label and "Available Constructions" in (child as Label).text:
			hiding = true
			(child as CanvasItem).visible = false
			continue
		if hiding:
			if child is HBoxContainer or child is Button:
				(child as CanvasItem).visible = false
			elif child is Label:
				(child as CanvasItem).visible = false
			else:
				hiding = false


static func _hide_active_build_buttons(container: Node) -> void:
	for child in container.get_children():
		if str(child.name) == INJECT_HOST:
			continue
		if child is Button:
			var b := child as Button
			if "Build" in b.text or "Upgrade" in b.text or "Invest" in b.text:
				b.visible = false
				b.disabled = true
		elif child is HBoxContainer:
			for nested in child.get_children():
				if nested is Button:
					var nb := nested as Button
					if "Build" in nb.text or "Upgrade" in nb.text:
						nb.visible = false
						nb.disabled = true


static func _polish_row(row: HBoxContainer) -> void:
	if row == null:
		return
	var labels: Array[Label] = []
	for c in row.get_children():
		if c is Label:
			labels.append(c as Label)
	if labels.is_empty():
		return
	for lab in labels:
		_rewrite_pp_to_mandate(lab)
	if labels.size() == 1:
		_style_secondary(labels[0])
		return
	# MapRenderer row: [info] [green bonus] [Build]. Middle column is the bonus.
	var bonus := labels[1]
	_style_bonus(bonus)
	if labels[0] != bonus:
		_style_secondary(labels[0])


static func _rewrite_pp_to_mandate(lab: Label) -> void:
	if lab == null:
		return
	var t := str(lab.text)
	if " PP)" in t:
		lab.text = t.replace(" PP)", " Mandate)")
	elif t.ends_with(" PP"):
		lab.text = t.substr(0, t.length() - 3) + " Mandate"
	elif " PP " in t:
		lab.text = t.replace(" PP ", " Mandate ")


static func _style_header(lab: Label) -> void:
	if lab == null:
		return
	var floor_px := _floor_px()
	lab.add_theme_font_size_override("font_size", maxi(floor_px, 14))
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.clip_text = false


static func _style_secondary(lab: Label) -> void:
	if lab == null:
		return
	var floor_px := _floor_px()
	var current := int(lab.get_theme_font_size("font_size"))
	lab.add_theme_font_size_override("font_size", maxi(floor_px, current))
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.clip_text = false
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL


static func _style_bonus(lab: Label) -> void:
	if lab == null:
		return
	if str(lab.name) != BONUS_NAME:
		lab.name = BONUS_NAME
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_bonus_label(lab)
	else:
		lab.add_theme_font_size_override("font_size", _floor_px())
		lab.modulate = Color(0.6, 0.9, 0.7)
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.clip_text = false
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.size_flags_vertical = Control.SIZE_SHRINK_BEGIN


static func _floor_px() -> int:
	if typeof(UiTextScale) != TYPE_NIL:
		return UiTextScale.secondary_floor()
	return 14
