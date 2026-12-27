# scripts/agents/AgentGenerator.gd
class_name AgentGenerator
extends Node

const NATION_NAME_POOLS := {
	"USA": {
		"male_first": ["Ethan", "Marcus", "Nathaniel", "Jordan"],
		"female_first": ["Sophia", "Lila", "Aisha", "Harper"],
		"last": ["Brooks", "Ramirez", "Hale", "Pierce", "Chen", "Kline", "Monroe", "Caldwell"],
	},
	"GER": {
		"male_first": ["Klaus", "Hans", "Felix", "Otto"],
		"female_first": ["Elena", "Greta", "Ingrid", "Nina"],
		"last": ["Weber", "Richter", "Brandt", "Hoffmann", "Kruger", "Holtz", "Steiner", "Falk"],
	},
	"ENG": {
		"male_first": ["Oliver", "Thomas", "Henry", "James"],
		"female_first": ["Charlotte", "Amelia", "Evelyn", "Grace"],
		"last": ["Ashford", "Reid", "Greer", "Shaw", "Talbot", "Moore", "Whitaker", "Palmer"],
	},
	"ITA": {
		"male_first": ["Marco", "Alessandro", "Luca", "Paolo"],
		"female_first": ["Giulia", "Chiara", "Elena", "Francesca"],
		"last": ["Bellini", "Conti", "Ricci", "Esposito", "Moretti", "Ferrari", "Gentile", "Bianchi"],
	},
	"FRA": {
		"male_first": ["Henri", "Jean", "Louis", "Pierre"],
		"female_first": ["Claire", "Sophie", "Isabelle", "Camille"],
		"last": ["Moreau", "Dubois", "Lefevre", "Martin", "Bernard", "Laurent", "Petit", "Roux"],
	},
	"SOV": {
		"male_first": ["Ivan", "Dmitri", "Alexei", "Yuri"],
		"female_first": ["Olga", "Nadia", "Elena", "Tatiana"],
		"last": ["Petrov", "Sokolova", "Volkov", "Kuznetsova", "Morozov", "Orlov", "Smirnov", "Ivanov"],
	},
	"JAP": {
		"male_first": ["Hiroshi", "Kenji", "Takeshi", "Haruto"],
		"female_first": ["Yuki", "Aiko", "Mei", "Hana"],
		"last": ["Tanaka", "Nakamura", "Yamamoto", "Suzuki", "Watanabe", "Kobayashi", "Saito", "Ito"],
	},
	"POL": {
		"male_first": ["Jakub", "Piotr", "Marek", "Tomasz"],
		"female_first": ["Anna", "Ewa", "Magdalena", "Zofia"],
		"last": ["Nowak", "Kowalski", "Wisniewski", "Zielinski", "Lewandowski", "Kaminski", "Wozniak"],
	},
}

const FEMALE_PORTRAIT := "res://assets/graphics/portraits/agents/agent_female.png"
const MALE_PORTRAIT := "res://assets/graphics/portraits/agents/agent_male.png"
const ITA_MALE_PORTRAIT := "res://assets/graphics/portraits/agents/agent_italian.png"
const MALE_FALLBACK_PORTRAITS: Array[String] = [
	"res://assets/graphics/portraits/agents/agent_male.png",
	"res://assets/graphics/portraits/agents/double_agent.png",
	"res://assets/graphics/portraits/agents/elite_spy.png",
	"res://assets/graphics/portraits/agents/visionary_scientist.png",
]


static func generate_agent(
	country_tag: String,
	year: int = 1936,
	used_names: PackedStringArray = PackedStringArray(),
	used_portraits: PackedStringArray = PackedStringArray(),
) -> Agent:
	var agent := Agent.new()
	var tag := country_tag.strip_edges().to_upper()

	agent.agent_id = "%s_agent_unset" % tag.to_lower()
	agent.country_tag = tag
	var female: bool = (randi() % 2) == 0
	agent.gender = "female" if female else "male"
	agent.name = _generate_unique_name(tag, female, used_names)
	agent.birth_year = year - randi_range(25, 42)
	agent.start_year = year
	agent.level = randi_range(1, 3)
	agent.experience = randi_range(50, 250) * agent.level

	agent.intelligence = randi_range(3, 8)
	agent.sabotage = randi_range(2, 7)
	agent.influence = randi_range(3, 8)
	agent.technology = randi_range(2, 7)
	agent.counter_intelligence = randi_range(2, 6)

	var specialty := randi() % 6
	match specialty:
		0:
			agent.intelligence = mini(10, agent.intelligence + 3)
		1:
			agent.sabotage = mini(10, agent.sabotage + 3)
		2:
			agent.influence = mini(10, agent.influence + 3)
		3:
			agent.technology = mini(10, agent.technology + 3)
		4:
			agent.counter_intelligence = mini(10, agent.counter_intelligence + 3)
		5:
			agent.intelligence = mini(10, agent.intelligence + 1)
			agent.counter_intelligence = mini(10, agent.counter_intelligence + 2)

	agent.status = "available"
	agent.current_mission_id = ""
	agent.mission_progress = 0.0
	agent.portrait_path = _portrait_for(tag, female, used_portraits)
	if agent.portrait_path.is_empty():
		agent.portrait_path = FEMALE_PORTRAIT if female else MALE_PORTRAIT

	return agent


static func _portrait_for(
	country_tag: String,
	female: bool,
	used_portraits: PackedStringArray = PackedStringArray(),
) -> String:
	var gender := "female" if female else "male"
	var picked := AgentPortraitCatalog.pick_portrait(country_tag, gender, used_portraits)
	if not picked.is_empty():
		return picked
	if female:
		return FEMALE_PORTRAIT
	var tag := country_tag.strip_edges().to_upper()
	if tag == "ITA" and ResourceLoader.exists(ITA_MALE_PORTRAIT):
		return ITA_MALE_PORTRAIT
	var pool: Array[String] = []
	for path in MALE_FALLBACK_PORTRAITS:
		if ResourceLoader.exists(path):
			pool.append(path)
	if pool.is_empty():
		return MALE_PORTRAIT
	return pool[randi() % pool.size()]


static func _generate_unique_name(
	country_tag: String,
	female: bool,
	used_names: PackedStringArray,
) -> String:
	var taken: Dictionary = {}
	for existing in used_names:
		taken[str(existing).strip_edges()] = true
	var name_txt := _generate_name(country_tag, female)
	var guard := 0
	while taken.has(name_txt) and guard < 80:
		name_txt = _generate_name(country_tag, female)
		guard += 1
	if taken.has(name_txt):
		var suffix := 2
		var base := name_txt
		while taken.has(name_txt) and suffix < 40:
			name_txt = "%s %d" % [base, suffix]
			suffix += 1
	return name_txt


static func _generate_name(country_tag: String, female: bool) -> String:
	var tag := country_tag.strip_edges().to_upper()
	var pool: Dictionary = NATION_NAME_POOLS.get(tag, {}) as Dictionary
	if pool.is_empty():
		pool = NATION_NAME_POOLS.get("USA", {}) as Dictionary
	var first_key := "female_first" if female else "male_first"
	var firsts: Array = pool.get(first_key, []) as Array
	if firsts.is_empty():
		firsts = pool.get("first", []) as Array
	var lasts: Array = pool.get("last", []) as Array
	if firsts.is_empty() or lasts.is_empty():
		return "%s Operative %d" % [tag, randi_range(100, 999)]
	var first: String = str(firsts[randi() % firsts.size()])
	var last: String = str(lasts[randi() % lasts.size()])
	return "%s %s" % [first, last]
