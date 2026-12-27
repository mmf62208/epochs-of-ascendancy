# scripts/ui/ProvinceHudMount.gd
## Attaches construction controls + scrollbar guard onto InfoPanel without
## editing MapRenderer.gd.
class_name ProvinceHudMount
extends Node

const CONSTRUCTION_NAME := "ProvinceConstruction"
const STATIONED_NAME := "ProvinceStationedUnits"
const GUARD_NAME := "ProvinceInfoScrollGuardView"

var _bound_pid: int = -999


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	var tree := get_tree()
	if tree != null and not tree.node_added.is_connected(_on_node_added):
		tree.node_added.connect(_on_node_added)
	if typeof(MapManager) != TYPE_NIL and MapManager.has_signal("province_selected"):
		if not MapManager.province_selected.is_connected(_on_province_selected):
			MapManager.province_selected.connect(_on_province_selected)
	call_deferred("_scan")


func _process(_delta: float) -> void:
	sync_to_selected_province()
	var tree := get_tree()
	MapHoverModalGuard.tick(tree)
	# Live MapRenderer.show_info_panel / Search / 0.12s readability re-show
	# land rows AFTER the pid-change polish. Re-apply every frame while the
	# inspector is open so sea / foreign chrome cannot leak a stale Roma line.
	if tree == null or tree.root == null:
		return
	var panel := tree.root.find_child("InfoPanel", true, false) as Control
	if panel != null and panel.visible:
		_polish_inspector(tree, _live_selected_pid())


func _on_node_added(n: Node) -> void:
	if n == null:
		return
	if str(n.name) == "InfoPanel" or str(n.name) == "InfoContent" or str(n.name) == "SpecialSitesContainer":
		call_deferred("_scan")
		call_deferred("_repolish")
		return
	var parent := n.get_parent()
	if parent != null and str(parent.name) == "InfoContent" and parent is VBoxContainer:
		call_deferred("_reorder_content", parent as VBoxContainer)
		call_deferred("_repolish")


func _scan() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var panel := tree.root.find_child("InfoPanel", true, false)
	if panel is Control:
		_mount_on_panel(panel as Control)
	ProvinceConstructionReadability.polish_in_tree(tree)


func _mount_on_panel(panel: Control) -> void:
	if not panel.visibility_changed.is_connected(_on_info_panel_visibility_changed):
		panel.visibility_changed.connect(_on_info_panel_visibility_changed)
	var host: Node = panel.get_parent()
	if host == null:
		host = panel
	# Sibling of InfoPanel so clip_contents cannot hide the gutter Control.
	# Name ends with View so MapRenderer._is_mouse_over_blocking_ui walks to it.
	var existing_guard := host.get_node_or_null(GUARD_NAME)
	if existing_guard == null and panel.get_node_or_null(GUARD_NAME) == null:
		var guard: Control = (load("res://scripts/ui/ProvinceInfoScrollGuard.gd") as GDScript).new()
		guard.name = GUARD_NAME
		host.add_child(guard)
		if guard.has_method("bind_panel"):
			guard.call("bind_panel", panel)
	var content := panel.get_node_or_null("InfoScroll/InfoContentMargin/InfoContent") as VBoxContainer
	if content == null:
		content = panel.get_node_or_null("InfoScroll/InfoContent") as VBoxContainer
	if content == null:
		return
	var existing := content.get_node_or_null(CONSTRUCTION_NAME)
	if existing == null:
		var panel_script: GDScript = load("res://scripts/ui/ProvinceConstructionPanel.gd") as GDScript
		if panel_script != null:
			var cons: Node = panel_script.new()
			cons.name = CONSTRUCTION_NAME
			content.add_child(cons)
			existing = cons
	_ensure_stationed(content)
	_reorder_content(content)
	_bind_selected(existing)
	ProvinceConstructionReadability.polish_from(self)


func _reorder_content(content: VBoxContainer) -> void:
	if content == null:
		return
	ProvincePanelLayout.apply_three_tier(content)


func _on_info_panel_visibility_changed() -> void:
	# Inspector Close must drop Search LineEdit focus and MapRenderer Close-camera
	# lock so edge-pan / WASD / drag resume (Play 4ff0dc96 camera freeze).
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var panel := tree.root.find_child("InfoPanel", true, false)
	if panel is CanvasItem and (panel as CanvasItem).visible:
		return
	ProvinceConstructionReadability.hide_hover_tooltip(tree)
	MapHoverModalGuard.hide_in_tree(tree)
	MapViewInput.restore_map_nav_after_chrome(tree.root.get_viewport())


func _on_province_selected(pid: int) -> void:
	_bound_pid = -999
	_apply_province(pid)


func sync_to_selected_province() -> void:
	if not _has_map_renderer():
		return
	var pid := _live_selected_pid()
	if pid != _bound_pid:
		_apply_province(pid)
		return
	_refresh_stationed(pid)


func _refresh_stationed(pid: int) -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var st := tree.root.find_child(STATIONED_NAME, true, false)
	if st != null and st.has_method("bind_province"):
		st.call("bind_province", pid)


func _has_map_renderer() -> bool:
	return _map_renderer() != null


func _map_renderer() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null:
		mr = tree.root.find_child("MapRenderer", true, false)
	if mr != null and "selected_province_id" in mr:
		return mr
	return null


func _live_selected_pid() -> int:
	var mr := _map_renderer()
	if mr != null:
		return int(mr.get("selected_province_id"))
	return -1


func _ensure_stationed(content: VBoxContainer) -> void:
	if content == null:
		return
	if content.get_node_or_null(STATIONED_NAME) != null:
		return
	var st_script: GDScript = load("res://scripts/ui/ProvinceStationedUnits.gd") as GDScript
	if st_script == null:
		return
	var st: Node = st_script.new()
	st.name = STATIONED_NAME
	content.add_child(st)


func _apply_province(pid: int) -> void:
	_bound_pid = pid
	var tree := get_tree()
	ProvinceConstructionReadability.hide_hover_tooltip(tree)
	if tree != null and tree.root != null:
		var cons := tree.root.find_child(CONSTRUCTION_NAME, true, false)
		if cons != null and cons.has_method("bind_province"):
			cons.call("bind_province", pid)
		var st := tree.root.find_child(STATIONED_NAME, true, false)
		if st != null and st.has_method("bind_province"):
			st.call("bind_province", pid)
		ProvinceConstructionReadability.polish_for_province(tree, pid)
		_polish_inspector(tree, pid)
		call_deferred("_repolish")
	reset_info_scroll()


static func reset_info_scroll(panel: Control = null) -> void:
	var scroll: ScrollContainer = null
	if panel != null:
		scroll = panel.get_node_or_null("InfoScroll") as ScrollContainer
	if scroll == null:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.root != null:
			var found := tree.root.find_child("InfoScroll", true, false)
			if found is ScrollContainer:
				scroll = found as ScrollContainer
	if scroll != null:
		PanelScroll.harden(scroll, 96.0)
		scroll.scroll_vertical = 0
		scroll.scroll_horizontal = 0


func _bind_selected(cons: Node) -> void:
	if not _has_map_renderer():
		return
	var pid := _live_selected_pid()
	if cons != null and cons.has_method("bind_province"):
		cons.call("bind_province", pid)
	var tree := get_tree()
	if tree != null and tree.root != null:
		var st := tree.root.find_child(STATIONED_NAME, true, false)
		if st != null and st.has_method("bind_province"):
			st.call("bind_province", pid)
	_bound_pid = pid
	reset_info_scroll()
	_polish_inspector(tree, pid)
	call_deferred("_repolish")


func _repolish() -> void:
	var tree := get_tree()
	if tree == null:
		return
	_polish_inspector(tree, _live_selected_pid())


func _polish_inspector(tree: SceneTree, pid: int) -> void:
	if tree == null or tree.root == null:
		return
	var panel := tree.root.find_child("InfoPanel", true, false) as Control
	if panel == null:
		return
	var province: Object = ProvinceInspectorPolish.resolve_province(tree, pid)
	var player := ""
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		player = str(LeaderManager.get_player_country_tag())
	ProvinceInspectorPolish.apply(panel, province, player)
	if MapHoverModalGuard.any_modal_open(tree):
		MapHoverModalGuard.hide_in_tree(tree)
