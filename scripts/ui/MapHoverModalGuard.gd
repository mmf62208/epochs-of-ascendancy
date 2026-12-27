# scripts/ui/MapHoverModalGuard.gd
## Suppress map ProvinceHoverTooltip while any modal is open, clamp hover
## cards inside the viewport, and strip land-only / debug dump from sea-zone
## and province glances — without editing scripts/map/.
class_name MapHoverModalGuard
extends RefCounted

const MODAL_NAMES: PackedStringArray = [
	"ProductionAssignmentScreen",
	"ProductionDesignPicker",
	"DesignPickerOverlay",
	"DesignPickerPopup",
	"SelectProductionDesign",
	"TechnologyScreen",
	"AgentAssignmentScreen",
	"LeaderAssignmentScreen",
	"DiplomacyView",
	"TradeMarketScreen",
	"NationalSpiritsScreen",
	"OpeningDecisionsPanel",
	"HistoryBriefingPanel",
	"MainMenu",
	"MenuPanel",
	"CampaignEndScreen",
]

const LAND_ONLY_NEEDLES: PackedStringArray = [
	"tank plant",
	"mandate",
	"sabotage",
	"open fight",
	"depot",
	"victory points",
	"vp:",
	"vp ",
	"infra:",
	"infra ",
	"dev:",
	"dev ",
	"development",
	"infrastructure",
]

const DEBUG_NEEDLES: PackedStringArray = [
	"✓ land,support",
	"✗ tank plant",
	"active research",
	"technology /",
]


static func any_modal_open(tree: SceneTree) -> bool:
	if tree == null or tree.root == null:
		return false
	for nm in MODAL_NAMES:
		var n := tree.root.find_child(nm, true, false)
		if n == null:
			continue
		if n is CanvasItem and (n as CanvasItem).is_visible_in_tree():
			if nm == "MainMenu" or nm == "MenuPanel":
				return true
			if n is Control:
				var c := n as Control
				if c.size.x >= 80.0 and c.size.y >= 80.0:
					return true
			else:
				return true
		if n is CanvasLayer and (n as CanvasLayer).visible:
			return true
	return false


static func tick(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var hover := find_hover_tooltip(tree)
	if hover == null:
		_polish_march_chip(tree)
		return
	if any_modal_open(tree):
		_hide_hover(hover)
		_polish_march_chip(tree)
		return
	_polish_hover_contents(hover)
	clamp_control_in_viewport(hover, tree, 12.0)
	_polish_march_chip(tree)


static func find_hover_tooltip(tree: SceneTree) -> Control:
	if tree == null or tree.root == null:
		return null
	var n := tree.root.find_child("ProvinceHoverTooltip", true, false)
	if n is Control:
		return n as Control
	return null


static func hide_in_tree(tree: SceneTree) -> void:
	_hide_hover(find_hover_tooltip(tree))


static func polish_hover_text(text: String, is_sea: bool = false) -> String:
	var raw := UiSafeGlyphs.sanitize_province_hover(UiSafeGlyphs.sanitize(text))
	raw = raw.replace("🌊", "Coast").replace("⚓", "Port")
	var lines := raw.split("\n")
	var kept: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	for line_v in lines:
		var line := str(line_v).strip_edges()
		if line.is_empty():
			continue
		var low := line.to_lower()
		if _is_debug_dump(low):
			continue
		if is_sea and _is_land_only_line(low):
			continue
		if "technology" in low and ("active research" in low or "research:" in low):
			continue
		if low.begins_with("routes: routes"):
			line = line.replace("routes: routes:", "routes:")
			line = line.replace("routes: routes", "routes")
		var key := line.to_lower()
		if seen.has(key):
			continue
		if _is_duplicate_air_token(line, kept):
			continue
		seen[key] = true
		kept.append(line)
	return "\n".join(kept)


static func sea_hover_text(zone_name: String, strait: String = "", naval: String = "", trade: String = "") -> String:
	var bits: PackedStringArray = PackedStringArray()
	var nm := zone_name.strip_edges()
	if nm.is_empty():
		nm = "Sea zone"
	bits.append(nm)
	if not strait.strip_edges().is_empty():
		bits.append(strait.strip_edges())
	else:
		bits.append("Open water")
	if not naval.strip_edges().is_empty():
		bits.append(naval.strip_edges())
	if not trade.strip_edges().is_empty():
		bits.append(trade.strip_edges())
	return "\n".join(bits)


static func clamp_control_in_viewport(ctrl: Control, tree: SceneTree, margin: float = 12.0) -> void:
	if ctrl == null or not is_instance_valid(ctrl) or not ctrl.visible:
		return
	var vp := Rect2(Vector2.ZERO, Vector2(1280, 800))
	if tree != null and tree.root != null:
		var vis := tree.root.get_visible_rect()
		if vis.size.x >= 8.0:
			vp = vis
	var sz := ctrl.size
	if sz.x < 4.0 or sz.y < 4.0:
		sz = ctrl.get_combined_minimum_size()
	if sz.x < 4.0:
		sz.x = 190.0
	if sz.y < 4.0:
		sz.y = 48.0
	var placed := RetrowaveTheme.clamp_tooltip_rect(
		sz,
		vp,
		Rect2(ctrl.position, Vector2(1, 1)),
		margin
	)
	ctrl.position = placed.position
	if ctrl.has_method("reset_size"):
		pass
	if placed.size.x > 4.0:
		ctrl.size = placed.size


static func _hide_hover(hover: Control) -> void:
	if hover == null or not is_instance_valid(hover):
		return
	if hover.has_method("hide_tooltip"):
		hover.call("hide_tooltip")
	else:
		hover.visible = false


static func _polish_hover_contents(hover: Control) -> void:
	if hover == null:
		return
	if "max_width" in hover:
		var cur := float(hover.get("max_width"))
		if cur < 280.0:
			hover.set("max_width", 280.0)
	var rich := hover.find_child("RichTextLabel", true, false) as RichTextLabel
	if rich == null:
		for child in hover.find_children("*", "RichTextLabel", true, false):
			if child is RichTextLabel:
				rich = child as RichTextLabel
				break
	if rich == null:
		return
	var sea := _text_looks_sea(rich.text)
	var polished := polish_hover_text(rich.text, sea)
	if polished != rich.text:
		rich.text = polished
	if hover.has_method("reset_size"):
		hover.call("reset_size")


static func _text_looks_sea(text: String) -> bool:
	var low := text.to_lower()
	if "sea zone" in low or "strait" in low or "chokepoint" in low:
		return true
	if "ocean" in low or "waters" in low:
		return true
	return false


static func _is_debug_dump(low: String) -> bool:
	for n in DEBUG_NEEDLES:
		if n in low:
			return true
	if "✗" in low and ("tank" in low or "plant" in low):
		return true
	if low.begins_with("✓ land") or low.begins_with("✗ tank"):
		return true
	return false


static func _is_land_only_line(low: String) -> bool:
	for n in LAND_ONLY_NEEDLES:
		if n in low:
			return true
	return false


static func _is_duplicate_air_token(line: String, kept: PackedStringArray) -> bool:
	var compact := line.to_lower().replace(" ", "")
	if compact == "air,air" or compact == "airair":
		return true
	if line.to_lower() == "air,air":
		return true
	for prev in kept:
		if prev.to_lower() == line.to_lower():
			return true
	return false


static func _polish_march_chip(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var chip := tree.root.find_child("MarchPreviewChip", true, false) as Control
	if chip == null or not chip.visible:
		return
	var lab := chip as Label
	if lab == null:
		lab = chip.find_child("Label", true, false) as Label
	if lab == null:
		return
	lab.clip_text = false
	lab.autowrap_mode = TextServer.AUTOWRAP_OFF
	var txt := lab.text
	var paused := _game_paused()
	if not paused:
		txt = txt.replace(" · unpause to walk", "")
		txt = txt.replace(" · unpause to march", "")
		txt = txt.replace(" unpause to walk", "")
		txt = txt.replace(" unpause to march", "")
	if txt != lab.text:
		lab.text = txt
	var font := lab.get_theme_font("font")
	var fsize := lab.get_theme_font_size("font_size")
	if fsize <= 0:
		fsize = 14
	var w := 160.0
	if font != null:
		w = font.get_string_size(lab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x + 16.0
	lab.custom_minimum_size.x = maxf(lab.custom_minimum_size.x, w)
	clamp_control_in_viewport(chip, tree, 12.0)


static func _game_paused() -> bool:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return false
	var tm := (loop as SceneTree).root.get_node_or_null("TimeManager")
	if tm != null and tm.has_method("is_paused"):
		return bool(tm.call("is_paused"))
	if tm != null and "paused" in tm:
		return bool(tm.get("paused"))
	return false
