# scripts/ui/ProvincePanelLayout.gd
## Mike T0-4 3-tier Province Info layout. Reorders InfoContent without MapRenderer.
class_name ProvincePanelLayout
extends RefCounted

## At-a-glance identity / status. Must sit at the top.
const TIER1_NAMES: PackedStringArray = [
	"LabelName",
	"LabelOwner",
	"LabelTerrain",
	"LabelLogistics",
	"LabelDev",
	"LabelFactories",
	"LabelSpecial",
]

## Direct player actions. Immediately under Tier 1; no scroll required to reach.
const TIER2_NAMES: PackedStringArray = [
	"ProvinceStationedUnits",
	"ProvinceConstruction",
	"LabelInvestStatus",
	"ProgressInvest",
	"LabelInvestModifiers",
	"BtnInvestInfrastructure",
	"BtnDevelopResource",
	"BtnCancelInvest",
	"BtnAssignAgent",
]

## Secondary / detailed stats below the fold.
const TIER3_NAMES: PackedStringArray = [
	"LabelPopulation",
	"LabelResources",
	"LabelCore",
	"LabelCombat",
	"LabelNationalHeader",
	"RichTextModifiers",
]

const PLAYER_ACTIONS_HEADER := "Player Actions"

## Typical InfoScroll inner height at 1280×800 (WorldMap.tscn 504 px).
const INFO_SCROLL_INNER_HEIGHT := 504.0


static func is_ai_planner_debug_line(text: String) -> bool:
	var t := _strip_bbcode(text)
	if t.is_empty():
		return false
	if "Fleet campaign" in t:
		return true
	if "Combat campaign" in t:
		return true
	if "Campaign decision" in t:
		return true
	if "Joint ops loop" in t:
		return true
	if "DEPLOY FLEET" in t:
		return true
	if "COMBAT SOFTEN" in t or "COMBAT PRESS" in t or "COMBAT HOLD" in t:
		return true
	if "strength=" in t and "@#" in t:
		return true
	if t.begins_with("COMBAT ") and "power=" in t:
		return true
	return false


static func filter_ai_planner_debug_lines(lines: PackedStringArray) -> PackedStringArray:
	var out: PackedStringArray = []
	for ln in lines:
		if is_ai_planner_debug_line(ln):
			continue
		out.append(ln)
	return out


static func apply_three_tier(content: VBoxContainer) -> void:
	if content == null:
		return
	var by_name: Dictionary = {}
	var extras: Array[Node] = []
	for child in content.get_children():
		if child == null:
			continue
		var nm := str(child.name)
		by_name[nm] = child
		if nm not in TIER1_NAMES and nm not in TIER2_NAMES and nm not in TIER3_NAMES:
			extras.append(child)
	var ordered: Array[Node] = []
	for nm in TIER1_NAMES:
		if by_name.has(nm):
			ordered.append(by_name[nm] as Node)
	for nm in TIER2_NAMES:
		if by_name.has(nm):
			ordered.append(by_name[nm] as Node)
	for extra in extras:
		ordered.append(extra)
	for nm in TIER3_NAMES:
		if by_name.has(nm):
			ordered.append(by_name[nm] as Node)
	var idx := 0
	for node in ordered:
		if node.get_parent() == content:
			content.move_child(node, idx)
			idx += 1


static func player_actions_index(content: Node) -> int:
	if content == null:
		return -1
	var cons := content.get_node_or_null("ProvinceConstruction")
	if cons == null:
		return -1
	return cons.get_index()


static func tier1_last_index(content: Node) -> int:
	if content == null:
		return -1
	var last := -1
	for nm in TIER1_NAMES:
		var n := content.get_node_or_null(nm)
		if n != null:
			last = maxi(last, n.get_index())
	return last


static func tier3_first_index(content: Node) -> int:
	if content == null:
		return -1
	var first := 9999
	for nm in TIER3_NAMES:
		var n := content.get_node_or_null(nm)
		if n != null:
			first = mini(first, n.get_index())
	return first if first < 9999 else -1


static func player_actions_above_secondary(content: Node) -> bool:
	var actions := player_actions_index(content)
	var t3 := tier3_first_index(content)
	if actions < 0 or t3 < 0:
		return false
	var t1 := tier1_last_index(content)
	if t1 >= 0 and actions <= t1:
		return false
	return actions < t3


static func player_actions_fit_without_scroll(construction: Control, scroll_inner_height: float = INFO_SCROLL_INNER_HEIGHT) -> bool:
	if construction == null:
		return false
	var bottom := construction.position.y + construction.size.y
	if construction.size.y <= 0.0:
		bottom = construction.position.y + construction.get_combined_minimum_size().y
	return bottom <= scroll_inner_height + 0.5


static func _strip_bbcode(text: String) -> String:
	var raw := text.replace("[/color]", " ")
	var out := ""
	var i := 0
	while i < raw.length():
		if raw[i] == "[":
			var close := raw.find("]", i)
			if close >= 0:
				i = close + 1
				continue
		out += raw[i]
		i += 1
	return out.strip_edges()
