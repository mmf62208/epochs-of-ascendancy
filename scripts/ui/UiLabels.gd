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
	var k := key.strip_edges().replace("-", "_").replace(" ", "_")
	if k.is_empty():
		return ""
	var parts := k.split("_", false)
	var out: PackedStringArray = []
	for p in parts:
		if p.is_empty():
			continue
		out.append(p.substr(0, 1).to_upper() + p.substr(1).to_lower())
	return " ".join(out)


## Opening-decision ids (`ita_autarky_iri` / `ita autarky iri`) become their
## catalog titles. Other snake_case ids title-case; already-human copy is kept.
## Reads the JSON catalog directly so class_name scripts used by -s tests never
## compile against autoloads (OpeningDecisionsDomain.blob() uses GameData).
const OPENING_DECISIONS_PATH := "res://data/decisions/opening_1936.json"


static func decision_title(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return ""
	var titled := _opening_catalog_title(s)
	if titled.is_empty():
		titled = _opening_catalog_title(s.replace(" ", "_"))
	if not titled.is_empty():
		return titled
	var compact := s.replace(" ", "_")
	if compact == compact.to_lower() and (compact.contains("_") or s.contains(" ")):
		return humanize_key(compact)
	return s


static func _opening_catalog_title(choice_id: String) -> String:
	var want := choice_id.strip_edges()
	if want.is_empty():
		return ""
	var compact := want.replace(" ", "_")
	if not FileAccess.file_exists(OPENING_DECISIONS_PATH):
		return ""
	var f := FileAccess.open(OPENING_DECISIONS_PATH, FileAccess.READ)
	if f == null:
		return ""
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return ""
	var countries_v: Variant = (parsed as Dictionary).get("countries", {})
	if not (countries_v is Dictionary):
		return ""
	for tag in (countries_v as Dictionary).keys():
		var doc_v: Variant = (countries_v as Dictionary)[tag]
		if not (doc_v is Dictionary):
			continue
		var choices_v: Variant = (doc_v as Dictionary).get("choices", [])
		if not (choices_v is Array):
			continue
		for item in choices_v as Array:
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var cid := str((item as Dictionary).get("id", "")).strip_edges()
			if cid != want and cid != compact:
				continue
			var title := str((item as Dictionary).get("title", "")).strip_edges()
			if not title.is_empty():
				return title
	return ""
