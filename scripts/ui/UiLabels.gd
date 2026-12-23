# scripts/ui/UiLabels.gd
class_name UiLabels
extends RefCounted

## Human-readable labels for nation tags, trait keys, and mission categories.

const NATION_NAMES := {
	"GER": "Germany",
	"USA": "United States",
	"ENG": "United Kingdom",
	"FRA": "France",
	"ITA": "Italy",
	"SOV": "Soviet Union",
	"JAP": "Japan",
	"POL": "Poland",
	"CHI": "China",
	"CHN": "China",
	"SPA": "Spain",
	"TUR": "Turkey",
	"SWE": "Sweden",
	"AUS": "Austria",
	"HUN": "Hungary",
	"ROM": "Romania",
	"YUG": "Yugoslavia",
	"CZE": "Czechoslovakia",
	"HOL": "Netherlands",
	"BEL": "Belgium",
	"POR": "Portugal",
	"GRE": "Greece",
	"FIN": "Finland",
	"NOR": "Norway",
	"DEN": "Denmark",
	"SWI": "Switzerland",
	"CAN": "Canada",
	"AST": "Australia",
	"RAJ": "British Raj",
	"BRA": "Brazil",
	"MEX": "Mexico",
	"ARG": "Argentina",
}

const TRAIT_NAMES := {
	"saboteur_expert": "Saboteur Expert",
	"infantry_leader": "Infantry Leader",
	"tank_leader": "Tank Leader",
	"logistics_wizard": "Logistics Wizard",
	"combined_arms_master": "Combined Arms Master",
	"mountain_specialist": "Mountain Specialist",
	"artillery_expert": "Artillery Expert",
	"air_superiority": "Air Superiority",
	"naval_tactician": "Naval Tactician",
	"offensive_doctrine": "Offensive Doctrine",
	"defensive_doctrine": "Defensive Doctrine",
	"trickster": "Trickster",
	"engineer": "Engineer",
	"commando": "Commando",
}

const CATEGORY_NAMES := {
	"diplomacy": "Diplomacy",
	"diplomatic": "Diplomacy",
	"intelligence": "Intelligence",
	"sabotage": "Sabotage",
	"technology": "Technology",
	"counter_intelligence": "Counter-Intelligence",
	"biotech": "Biotech",
	"space": "Space",
}


static func nation(tag: String) -> String:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return ""
	if NATION_NAMES.has(t):
		return str(NATION_NAMES[t])
	return t


static func trait_label(key: String) -> String:
	var k := key.strip_edges()
	if k.is_empty():
		return ""
	var lk := k.to_lower()
	if TRAIT_NAMES.has(lk):
		return str(TRAIT_NAMES[lk])
	return humanize_key(k)


static func category(key: String) -> String:
	var k := key.strip_edges().to_lower()
	if k.is_empty():
		return ""
	if k == "diplomatic":
		k = "diplomacy"
	if CATEGORY_NAMES.has(k):
		return str(CATEGORY_NAMES[k])
	return humanize_key(k)


static func canonical_mission_category(key: String) -> String:
	var k := key.strip_edges().to_lower()
	if k == "diplomatic":
		return "diplomacy"
	return k


static func humanize_key(key: String) -> String:
	var k := key.strip_edges().replace("-", "_")
	if k.is_empty():
		return ""
	var parts := k.split("_", false)
	var out: PackedStringArray = []
	for p in parts:
		if p.is_empty():
			continue
		out.append(p.substr(0, 1).to_upper() + p.substr(1).to_lower())
	return " ".join(out)
