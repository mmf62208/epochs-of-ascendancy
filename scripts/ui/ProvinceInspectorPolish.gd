# scripts/ui/ProvinceInspectorPolish.gd
## Foreign / own / sea-zone inspector chrome without editing MapRenderer.gd.
class_name ProvinceInspectorPolish
extends RefCounted

const SEA_INSPECTOR := "SeaZoneInspector"
const LAND_HIDE_ON_SEA: PackedStringArray = [
	"LabelDev",
	"LabelFactories",
	"LabelSpecial",
	"LabelPopulation",
	"LabelResources",
	"LabelCore",
	"LabelCombat",
	"LabelNationalHeader",
	"RichTextModifiers",
	"BtnInvestInfrastructure",
	"BtnDevelop",
	"BtnDevelopResource",
	"BtnOpenFight",
	"BtnAttackProvince",
	"BtnAssignAgent",
	"ProgressInvest",
	"BtnCancelInvest",
	"LabelInvestStatus",
	"LabelInvestModifiers",
]

const HEX_COPY := "hex"
const VIS_META := "eoa_wave1_vis"
const KEEP_PARENTS: PackedStringArray = [
	"InfoContent",
	"InfoPanel",
	"InfoScroll",
	"InfoContentMargin",
	"ProvinceConstruction",
	"SeaZoneInspector",
]


static func apply(panel: Control, province: Object, player_tag: String) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var sea := is_sea_province(province)
	var owned := is_player_owned(province, player_tag)
	_restore_wave1_visibility(panel)
	_ensure_sea_inspector(panel)
	if sea:
		_apply_sea(panel, province)
		return
	_hide_sea_inspector(panel)
	_restore_land_labels(panel)
	if not owned:
		_apply_foreign(panel)
	else:
		_apply_own(panel, province)
	_replace_hex_copy(panel)
	_hide_open_fight_at_peace(panel, province, owned)


## Live Search / map-click / 0.12s tick: polish whatever InfoPanel is currently
## bound to MapRenderer.selected_province_id (falls back to MapRenderer.provinces
## when MapManager has not yet answered). Safe to call every frame.
static func apply_from_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var panel := _visible_info_panel(tree)
	if panel == null or not is_instance_valid(panel):
		return
	var pid := _live_selected_pid(tree)
	var province := resolve_province(tree, pid)
	var player := ""
	var lm := tree.root.get_node_or_null("LeaderManager")
	if lm != null and lm.has_method("get_player_country_tag"):
		player = str(lm.call("get_player_country_tag"))
	apply(panel, province, player)


static func resolve_province(tree: SceneTree, pid: int) -> Object:
	if pid <= 0:
		return null
	var mm := _map_manager()
	if mm != null and mm.has_method("get_province"):
		var from_mm: Variant = mm.call("get_province", pid)
		if from_mm is Object and from_mm != null:
			return from_mm as Object
	if tree == null or tree.root == null:
		return null
	var mr := _map_renderer(tree)
	if mr != null and "provinces" in mr:
		var bag: Variant = mr.get("provinces")
		if bag is Dictionary and (bag as Dictionary).has(pid):
			var hit: Variant = (bag as Dictionary)[pid]
			if hit is Object:
				return hit as Object
	return null


static func _live_selected_pid(tree: SceneTree) -> int:
	var mr := _map_renderer(tree)
	if mr != null and "selected_province_id" in mr:
		return int(mr.get("selected_province_id"))
	return -1


static func _visible_info_panel(tree: SceneTree) -> Control:
	if tree == null or tree.root == null:
		return null
	for n in tree.root.find_children("InfoPanel", "", true, false):
		if n is Control and (n as Control).visible:
			return n as Control
	return null


static func _map_renderer(tree: SceneTree) -> Node:
	if tree == null:
		return null
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null and tree.root != null:
		mr = tree.root.find_child("MapRenderer", true, false)
	return mr


static func is_sea_province(province: Object) -> bool:
	if province == null:
		return false
	if "is_sea" in province and bool(province.get("is_sea")):
		return true
	var terrain := ""
	if "terrain" in province:
		terrain = str(province.get("terrain")).strip_edges().to_lower()
	if terrain == "sea" or terrain == "ocean" or terrain == "water":
		return true
	var domain := ""
	if "domain" in province:
		domain = str(province.get("domain")).strip_edges().to_lower()
	if domain == "sea" or domain == "ocean":
		return true
	return false


static func is_player_owned(province: Object, player_tag: String) -> bool:
	if province == null:
		return false
	var t := player_tag.strip_edges().to_upper()
	if t.is_empty():
		return false
	var owner := ""
	var ctrl := ""
	if "owner_tag" in province:
		owner = str(province.get("owner_tag")).strip_edges().to_upper()
	if "controller_tag" in province:
		ctrl = str(province.get("controller_tag")).strip_edges().to_upper()
	return owner == t or ctrl == t


static func sea_inspector_text(province: Object) -> String:
	var name := "Sea zone"
	if province != null and "name" in province:
		var nm := str(province.get("name")).strip_edges()
		if not nm.is_empty():
			name = nm
	var strait := _strait_line(province)
	var naval := "Naval presence: none spotted"
	var trade := "Trade / supply: sea lane"
	return "%s\n%s\n%s\n%s" % [name, strait, naval, trade]


static func _apply_sea(panel: Control, province: Object) -> void:
	_clear_stale_status(panel)
	for nm in LAND_HIDE_ON_SEA:
		_remember_and_hide_named(panel, nm)
	_remember_and_hide_named(panel, "ProvinceConstruction")
	_remember_and_hide_named(panel, "SpecialSitesContainer")
	_remember_and_hide_named(panel, "LabelSpecialSitesHeader")
	_remember_and_hide_named(panel, "HudMountAvailableConstructions")
	_hide_matching_copy(panel, func(text: String) -> bool: return _is_sea_land_chrome(text))
	var sea := panel.find_child(SEA_INSPECTOR, true, false) as Control
	if sea != null:
		sea.visible = true
		var body := sea.find_child("SeaZoneBody", true, false) as Label
		if body != null:
			body.text = sea_inspector_text(province)
	_remember_and_hide_named(panel, "BtnOpenFight")
	_remember_and_hide_named(panel, "BtnAttackProvince")
	_remember_and_hide_named(panel, "BtnAssignAgent")


static func _apply_foreign(panel: Control) -> void:
	_clear_stale_status(panel)
	_remember_and_hide_named(panel, "BtnOpenFight")
	_remember_and_hide_named(panel, "BtnAttackProvince")
	_remember_and_hide_named(panel, "BtnInvestInfrastructure")
	_remember_and_hide_named(panel, "ProgressInvest")
	_remember_and_hide_named(panel, "BtnCancelInvest")
	_remember_and_hide_named(panel, "LabelInvestStatus")
	_remember_and_hide_named(panel, "LabelInvestModifiers")
	_remember_and_hide_named(panel, "SpecialSitesContainer")
	_remember_and_hide_named(panel, "LabelSpecialSitesHeader")
	_remember_and_hide_named(panel, "HudMountAvailableConstructions")
	_remember_and_hide_named(panel, "BtnDevelop")
	_remember_and_hide_named(panel, "BtnDevelopResource")
	var cons := panel.find_child("ProvinceConstruction", true, false)
	if cons != null:
		_strip_not_your_province_spam(cons)
		_hide_matching_copy(cons, func(text: String) -> bool: return _is_foreign_invest_chrome(text))
	_hide_matching_copy(panel, func(text: String) -> bool: return _is_foreign_invest_chrome(text))


static func _apply_own(panel: Control, province: Object) -> void:
	_dedupe_airfield_airport(panel)
	_sync_factory_count(panel, province)
	var landlocked := not _can_show_port(province)
	if landlocked:
		_hide_port_none_rows(panel)


static func _hide_open_fight_at_peace(panel: Control, province: Object, owned: bool) -> void:
	if owned:
		return
	_hide_named(panel, "BtnOpenFight")
	_hide_named(panel, "BtnAttackProvince")
	if province == null:
		return


static func _ensure_sea_inspector(panel: Control) -> void:
	if panel.find_child(SEA_INSPECTOR, true, false) != null:
		return
	var content := panel.find_child("InfoContent", true, false) as VBoxContainer
	if content == null:
		content = panel as VBoxContainer
	if content == null:
		return
	var box := VBoxContainer.new()
	box.name = SEA_INSPECTOR
	box.visible = false
	box.add_theme_constant_override("separation", 4)
	var hdr := Label.new()
	hdr.name = "SeaZoneHeader"
	hdr.text = "Sea Zone"
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_column_header(hdr)
	box.add_child(hdr)
	var body := Label.new()
	body.name = "SeaZoneBody"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.clip_text = false
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(body)
	box.add_child(body)
	content.add_child(box)


static func _hide_sea_inspector(panel: Control) -> void:
	var sea := panel.find_child(SEA_INSPECTOR, true, false) as CanvasItem
	if sea != null:
		sea.visible = false


static func _restore_land_labels(panel: Control) -> void:
	for nm in [
		"LabelDev",
		"LabelFactories",
		"LabelSpecial",
		"LabelPopulation",
		"LabelResources",
		"LabelCore",
		"LabelCombat",
		"LabelNationalHeader",
		"BtnInvestInfrastructure",
		"BtnDevelop",
		"BtnDevelopResource",
		"BtnAssignAgent",
		"ProgressInvest",
		"BtnCancelInvest",
		"LabelInvestStatus",
		"LabelInvestModifiers",
		"ProvinceConstruction",
		"SpecialSitesContainer",
		"LabelSpecialSitesHeader",
		"HudMountAvailableConstructions",
	]:
		var n := panel.find_child(nm, true, false) as CanvasItem
		if n != null:
			n.visible = true


static func _dedupe_airfield_airport(panel: Control) -> void:
	var spec := panel.find_child("LabelSpecial", true, false) as Label
	if spec == null:
		return
	var t := spec.text
	if "Airfield" in t and "Airport" in t:
		t = t.replace("Airport (Lv.2)", "").replace("Airport", "")
		while "  " in t:
			t = t.replace("  ", " ")
		t = t.replace(", ,", ",").replace("·  ·", "·")
		spec.text = t.strip_edges()
	var cons := panel.find_child("ProvinceConstruction", true, false)
	if cons == null:
		return
	var saw_air := false
	for child in cons.find_children("*", "Label", true, false):
		if not (child is Label):
			continue
		var lab := child as Label
		var low := lab.text.to_lower()
		if "airfield" in low or "airport" in low:
			if saw_air and "airport" in low:
				lab.get_parent().visible = false
			else:
				saw_air = true
				if "airport" in low:
					lab.text = lab.text.replace("Airport", "Airfield")


static func _sync_factory_count(panel: Control, province: Object) -> void:
	var count := 0
	if province != null and "factories" in province:
		count = int(province.get("factories"))
	var glance := panel.find_child("LabelFactories", true, false) as Label
	var cons := panel.find_child("ProvinceConstruction", true, false)
	if cons != null:
		if glance != null:
			glance.visible = false
		for child in cons.find_children("*", "Label", true, false):
			if not (child is Label):
				continue
			var lab := child as Label
			if lab.text.begins_with("Factory"):
				if "None" in lab.text and count > 0:
					lab.text = lab.text.replace("None", str(count))
				elif count > 0 and "Factory" in lab.text:
					pass
	elif glance != null:
		glance.text = "Factories: %d" % count
		glance.visible = true


static func _hide_port_none_rows(panel: Control) -> void:
	var cons := panel.find_child("ProvinceConstruction", true, false)
	if cons == null:
		return
	for child in cons.find_children("*", "Label", true, false):
		if not (child is Label):
			continue
		var lab := child as Label
		var t := lab.text
		if t.begins_with("Port") and ("None" in t or "Max level" in t):
			lab.visible = false
			var wrap := lab.get_parent()
			if wrap != null and wrap != panel and str(wrap.name) != "InfoContent" and str(wrap.name) != "ProvinceConstruction":
				(wrap as CanvasItem).visible = false


static func _can_show_port(province: Object) -> bool:
	if province == null or is_sea_province(province):
		return false
	if province.has_method("resolve_has_port") and bool(province.call("resolve_has_port")):
		return true
	var domain := ""
	if "domain" in province:
		domain = str(province.get("domain")).strip_edges().to_lower()
	if domain in ["coastal_land", "coastal", "strait"]:
		return true
	var tags_blob := ""
	if "tags" in province:
		tags_blob = str(province.get("tags")).to_lower()
	if "coast" in tags_blob or "port" in tags_blob or "harbor" in tags_blob:
		return true
	var pid := 0
	if "id" in province:
		pid = int(province.get("id"))
	if pid > 0:
		var mm := _map_manager()
		if mm != null and mm.has_method("get_adjacent_provinces"):
			var adj: Variant = mm.call("get_adjacent_provinces", pid, false)
			if adj is Array:
				for n_id in adj as Array:
					if not mm.has_method("get_province"):
						break
					var n: Variant = mm.call("get_province", int(n_id))
					if n is Object and "is_sea" in n and bool(n.get("is_sea")):
						return true
			return false
	return false


static func _map_manager() -> Node:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	return (loop as SceneTree).root.get_node_or_null("MapManager")


static func _strip_not_your_province_spam(root: Node) -> void:
	if root == null:
		return
	for child in root.find_children("UnaffordableReason", "", true, false):
		if child is Label and "Not your province" in (child as Label).text:
			(child as CanvasItem).visible = false
	var cons := root as CanvasItem
	if cons != null:
		# Hide player build buttons on foreign land.
		for b in root.find_children("*", "Button", true, false):
			if b is Button:
				var txt := (b as Button).text
				if "Build" in txt or "Invest" in txt or "Upgrade" in txt or "Open fight" in txt:
					(b as CanvasItem).visible = false


static func _replace_hex_copy(root: Node) -> void:
	if root == null:
		return
	for child in root.find_children("*", "Label", true, false):
		if not (child is Label):
			continue
		var lab := child as Label
		if HEX_COPY in lab.text:
			lab.text = lab.text.replace("this hex.", "this province.").replace(" hex", " province")


static func _strait_line(province: Object) -> String:
	if province == null:
		return "Open water"
	var blob := ""
	if "name" in province:
		blob += str(province.get("name")) + " "
	if "tags" in province:
		blob += str(province.get("tags")) + " "
	if "special_features" in province:
		blob += str(province.get("special_features"))
	var low := blob.to_lower()
	if "strait" in low or "chokepoint" in low or "canal" in low:
		return "Strait / chokepoint"
	return "Open water"


static func _hide_named(panel: Control, nm: String) -> void:
	_remember_and_hide_named(panel, nm)


static func _remember_and_hide_named(panel: Control, nm: String) -> void:
	if panel == null or nm.is_empty():
		return
	var n := panel.find_child(nm, true, false) as CanvasItem
	_remember_and_hide(n)


static func _remember_and_hide(n: CanvasItem) -> void:
	if n == null or not is_instance_valid(n):
		return
	if not n.has_meta(VIS_META):
		n.set_meta(VIS_META, n.visible)
	n.visible = false


static func _restore_wave1_visibility(root: Node) -> void:
	if root == null:
		return
	if root is CanvasItem and root.has_meta(VIS_META):
		(root as CanvasItem).visible = bool(root.get_meta(VIS_META))
		root.remove_meta(VIS_META)
	for child in root.get_children():
		_restore_wave1_visibility(child)


static func _plain_text(n: Node) -> String:
	if n is Label:
		return (n as Label).text
	if n is Button:
		return (n as Button).text
	if n is RichTextLabel:
		var rtl := n as RichTextLabel
		var parsed := rtl.get_parsed_text()
		if parsed.strip_edges().is_empty():
			return rtl.text
		return parsed
	return ""


static func _clear_stale_status(panel: Control) -> void:
	if panel == null:
		return
	var status := panel.find_child("LabelInvestStatus", true, false) as Label
	if status != null:
		var low := str(status.text).strip_edges().to_lower()
		if "exceeds development" in low or "not your province" in low:
			status.text = ""
			status.tooltip_text = ""
		_remember_and_hide(status)
	var btn := panel.find_child("BtnInvestInfrastructure", true, false) as Button
	if btn != null:
		var tip := str(btn.tooltip_text).strip_edges().to_lower()
		if "exceeds development" in tip or "not your province" in tip:
			btn.tooltip_text = ""
		_remember_and_hide(btn)
	# Any leftover Roma "Infrastructure exceeds development" line, wherever it sits.
	var nodes: Array[Node] = []
	_collect_text_nodes(panel, nodes)
	for n in nodes:
		if not (n is CanvasItem):
			continue
		var low2 := _plain_text(n).strip_edges().to_lower()
		if "exceeds development" in low2 or "not your province" in low2:
			if n is Label:
				(n as Label).text = ""
			_remember_and_hide(n as CanvasItem)


static func _is_sea_land_chrome(text: String) -> bool:
	var t := text.strip_edges()
	if t.is_empty():
		return false
	var low := t.to_lower()
	if "assign agent" in low:
		return false
	if "sea zone" in low:
		return false
	if t.begins_with("Development:") or t.begins_with("Factories:") or t.begins_with("Population:"):
		return true
	if t.begins_with("Combat:") or "combat: width" in low:
		return true
	if t.begins_with("Special:") or "special sites" in low or "no special sites" in low:
		return true
	if "need" in low and "mandate" in low:
		return true
	if "sabotage" in low or "repair winning" in low or "engineers" in low:
		return true
	if t.begins_with("Infrastructure ·") or "infrastructure · lv" in low:
		return true
	if "not your province" in low or "exceeds development" in low:
		return true
	if "available constructions" in low:
		return true
	if "select a land province" in low:
		return true
	if "open fight" in low:
		return true
	return false


static func _is_foreign_invest_chrome(text: String) -> bool:
	var t := text.strip_edges()
	if t.is_empty():
		return false
	var low := t.to_lower()
	if "assign agent" in low:
		return false
	if "not your province" in low:
		return true
	if "need" in low and "mandate" in low:
		return true
	if t.begins_with("Infrastructure ·") or "infrastructure · lv" in low:
		return true
	if "special sites" in low or "no special sites" in low:
		return true
	if "sabotage" in low or "repair winning" in low or "engineers" in low:
		return true
	if "exceeds development" in low:
		return true
	if "open fight" in low:
		return true
	if t.begins_with("Develop ") or "develop coal" in low:
		return true
	return false


static func _hide_matching_copy(root: Node, pred: Callable) -> void:
	if root == null or not pred.is_valid():
		return
	var nodes: Array[Node] = []
	_collect_text_nodes(root, nodes)
	for n in nodes:
		if not (n is CanvasItem):
			continue
		if not pred.call(_plain_text(n)):
			continue
		_remember_and_hide(n as CanvasItem)
		var p := n.get_parent()
		if p is CanvasItem and not (str(p.name) in KEEP_PARENTS):
			if p.get_child_count() <= 8:
				_remember_and_hide(p as CanvasItem)


static func _collect_text_nodes(root: Node, out: Array[Node]) -> void:
	if root == null:
		return
	if root is Label or root is Button or root is RichTextLabel:
		out.append(root)
	for child in root.get_children():
		_collect_text_nodes(child, out)
