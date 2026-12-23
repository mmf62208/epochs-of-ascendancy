# scripts/production/StartingDesignPools.gd
class_name StartingDesignPools
extends RefCounted

## 1936 (and later) starting / AI production design ids by nation.
## Display-and-start-pool only: does not change combat math.

static func infantry(tag: String, year: int = 1936) -> String:
	var t := tag.strip_edges().to_upper()
	if year >= 1942 and t == "USA":
		return "infantry_m1_garand"
	match t:
		"USA":
			return "infantry_m1903_springfield"
		"ENG":
			return "infantry_lee_enfield"
		"ITA":
			return "infantry_carcano_m91"
		"GER":
			return "infantry_k98_bolt_action"
		"FRA":
			return "infantry_mas36"
		"SOV":
			return "infantry_mosin_nagant"
		"JAP":
			return "infantry_arisaka_type38"
		"POL":
			return "infantry_wz98_mauser"
		_:
			return "infantry_k98_bolt_action"


static func armor(tag: String, year: int = 1936) -> String:
	var t := tag.strip_edges().to_upper()
	if year >= 1942:
		match t:
			"USA", "ENG":
				return "m4_sherman_medium_tank"
			"GER":
				return "panzer_iii_j_medium"
			"SOV":
				return "t34_medium_tank"
			"FRA":
				return "somua_s35_medium"
			"ITA":
				return "cv33_tankette"
			"JAP":
				return "jap_armor_1936"
	match t:
		"USA":
			return "usa_armor_1936"
		"ENG":
			return "eng_armor_1936"
		"GER":
			return "ger_armor_1936"
		"FRA":
			return "fra_armor_1936"
		"SOV":
			return "sov_armor_1936"
		"ITA":
			return "cv33_tankette"
		"JAP":
			return "jap_armor_1936"
		_:
			return "usa_armor_1936"


static func air(tag: String, year: int = 1936) -> String:
	var t := tag.strip_edges().to_upper()
	if year >= 1942:
		match t:
			"USA":
				return "p51d_mustang"
			"ENG":
				return "spitfire_mk9_fighter"
	match t:
		"USA":
			return "usa_fighter_1936"
		"ENG":
			return "eng_fighter_1936"
		"ITA":
			return "ita_fighter_1936"
		_:
			return "usa_fighter_1936"


static func calendar_year() -> int:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		var tm: Node = tree.root.get_node_or_null("TimeManager")
		if tm != null and tm.has_method("get_current_year"):
			return int(tm.call("get_current_year"))
	return 1936
