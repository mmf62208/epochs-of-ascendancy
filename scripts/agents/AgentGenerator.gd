# scripts/agents/AgentGenerator.gd
class_name AgentGenerator
extends Node

const NATION_NAME_POOLS := {
	"USA": {
		"first": ["Ethan", "Sophia", "Marcus", "Jordan", "Lila", "Harper", "Nathaniel", "Aisha"],
		"last": ["Brooks", "Ramirez", "Hale", "Pierce", "Chen", "Kline", "Monroe", "Caldwell"],
	},
	"GER": {
		"first": ["Klaus", "Elena", "Hans", "Greta", "Felix", "Ingrid", "Otto", "Nina"],
		"last": ["Weber", "Richter", "Brandt", "Hoffmann", "Kruger", "Holtz", "Steiner", "Falk"],
	},
	"ENG": {
		"first": ["Oliver", "Charlotte", "Thomas", "Amelia", "Henry", "Evelyn", "James", "Grace"],
		"last": ["Ashford", "Reid", "Greer", "Shaw", "Talbot", "Moore", "Whitaker", "Palmer"],
	},
	"ITA": {
		"first": ["Marco", "Giulia", "Alessandro", "Chiara", "Luca", "Elena", "Paolo", "Francesca"],
		"last": ["Bellini", "Conti", "Ricci", "Esposito", "Moretti", "Ferrari", "Gentile", "Bianchi"],
	},
	"FRA": {
		"first": ["Henri", "Claire", "Jean", "Sophie", "Louis", "Isabelle", "Pierre", "Camille"],
		"last": ["Moreau", "Dubois", "Lefevre", "Martin", "Bernard", "Laurent", "Petit", "Roux"],
	},
	"SOV": {
		"first": ["Ivan", "Olga", "Dmitri", "Nadia", "Alexei", "Elena", "Yuri", "Tatiana"],
		"last": ["Petrov", "Sokolova", "Volkov", "Kuznetsova", "Morozov", "Orlov", "Smirnov", "Ivanov"],
	},
	"JAP": {
		"first": ["Hiroshi", "Yuki", "Kenji", "Aiko", "Takeshi", "Mei", "Haruto", "Hana"],
		"last": ["Tanaka", "Nakamura", "Yamamoto", "Suzuki", "Watanabe", "Kobayashi", "Saito", "Ito"],
	},
	"POL": {
		"first": ["Jakub", "Anna", "Piotr", "Ewa", "Marek", "Magdalena", "Tomasz"],
		"last": ["Nowak", "Kowalska", "Wisniewski", "Zielinski", "Lewandowska", "Kaminski", "Wozniak"],
	},
}


static func generate_agent(country_tag: String, year: int = 1936) -> Agent:
	var agent := Agent.new()

	agent.agent_id = "%s_agent_unset" % country_tag.to_lower()
	agent.country_tag = country_tag
	agent.name = _generate_name(country_tag)
	agent.birth_year = year - randi_range(25, 42)
	agent.start_year = year
	agent.level = randi_range(1, 3)
	agent.experience = randi_range(50, 250) * agent.level

	# Generate varied skill profiles
	agent.intelligence = randi_range(3, 8)
	agent.sabotage = randi_range(2, 7)
	agent.influence = randi_range(3, 8)
	agent.technology = randi_range(2, 7)
	agent.counter_intelligence = randi_range(2, 6)

	# Give some agents a specialty (enhanced for role diversity: diplomacy ~ influence, research/tech, spying/intel, sabotage, counter/stealth, hidden ops)
	var specialty := randi() % 6
	match specialty:
		0:
			agent.intelligence = min(10, agent.intelligence + 3)  # Master Spy / Intel
		1:
			agent.sabotage = min(10, agent.sabotage + 3)  # Saboteur
		2:
			agent.influence = min(10, agent.influence + 3)  # Diplomat / Influencer (Ascendancy lobbying, policy)
		3:
			agent.technology = min(10, agent.technology + 3)  # Researcher / Tech Specialist (projects, steal research)
		4:
			agent.counter_intelligence = min(10, agent.counter_intelligence + 3)  # Counter-Intel / Security (stay hidden, turn agents, secure)
		5:
			# Hybrid "Ghost" - balanced stealth boost + minor to intel/counter
			agent.intelligence = min(10, agent.intelligence + 1)
			agent.counter_intelligence = min(10, agent.counter_intelligence + 2)

	agent.status = "available"
	agent.current_mission_id = ""
	agent.mission_progress = 0.0

	# Wire new art-batch agent portraits
	var agent_portraits: Array[String] = [
		"res://assets/graphics/portraits/agents/double_agent.png",
		"res://assets/graphics/portraits/agents/elite_spy.png",
		"res://assets/graphics/portraits/agents/visionary_scientist.png",
		"res://assets/graphics/portraits/agents/agent_male.png",
		"res://assets/graphics/portraits/agents/agent_female.png",
	]
	var tag := country_tag.strip_edges().to_upper()
	if tag == "ITA" and ResourceLoader.exists("res://assets/graphics/portraits/agents/agent_italian.png"):
		agent.portrait_path = "res://assets/graphics/portraits/agents/agent_italian.png"
	else:
		agent.portrait_path = agent_portraits[randi() % agent_portraits.size()]
	if agent.portrait_path.is_empty() or not ResourceLoader.exists(agent.portrait_path):
		agent.portrait_path = "res://assets/graphics/portraits/agents/agent_male.png"

	return agent


static func _generate_name(country_tag: String) -> String:
	var tag := country_tag.strip_edges().to_upper()
	var pool: Dictionary = NATION_NAME_POOLS.get(tag, {}) as Dictionary
	if pool.is_empty():
		pool = NATION_NAME_POOLS.get("USA", {}) as Dictionary
	var firsts: Array = pool.get("first", []) as Array
	var lasts: Array = pool.get("last", []) as Array
	if firsts.is_empty() or lasts.is_empty():
		return "%s Operative %d" % [tag, randi_range(100, 999)]
	var first: String = str(firsts[randi() % firsts.size()])
	var last: String = str(lasts[randi() % lasts.size()])
	return "%s %s" % [first, last]
