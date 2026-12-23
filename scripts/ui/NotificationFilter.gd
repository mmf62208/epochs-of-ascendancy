# scripts/ui/NotificationFilter.gd
## HUD toast policy: keep player-relevant + major world/war/diplomatic events;
## drop routine AI infrastructure / doctrine / tech completion spam.
## News history still records every entry (filter is toast-only).
class_name NotificationFilter
extends RefCounted

const MAJOR_CATEGORIES: PackedStringArray = [
	"war",
	"combat",
	"military",
	"diplomatic",
	"espionage",
	"crisis",
	"hand_event",
	"revelation",
	"revelation_full",
	"epoch",
	"scandal",
	"capture",
	"death",
	"separatism",
	"sabotage",
	"golden",
]

const ROUTINE_AI_CATEGORIES: PackedStringArray = [
	"infrastructure",
	"econ",
	"doctrine",
	"technology",
	"training",
	"training_success",
	"training_warning",
	"training_critical",
]


static func should_toast(entry: Dictionary, player_tag: String = "") -> bool:
	if bool(entry.get("always_show", false)):
		return true
	if bool(entry.get("is_error", false)):
		return true
	var cat := str(entry.get("category", "general")).strip_edges().to_lower()
	if cat in MAJOR_CATEGORIES:
		return true
	var title := str(entry.get("title", ""))
	var body := str(entry.get("body", ""))
	if _is_routine_progress_line(title, body):
		return false
	var tag := player_tag.strip_edges().to_upper()
	if tag.is_empty():
		tag = _live_player_tag()
	if cat in ROUTINE_AI_CATEGORIES:
		if _mentions_player(title, body, tag):
			return true
		if _looks_like_other_nation(title, body, tag):
			return false
		# Infrastructure / doctrine / tech with no player tag is AI-world spam.
		return false
	if _is_routine_ai_title(title) and not _mentions_player(title, body, tag):
		return false
	return true


static func should_toast_simple(message: String, is_error: bool, player_tag: String = "") -> bool:
	if is_error:
		return true
	var msg := message.strip_edges()
	if msg.is_empty():
		return false
	if _is_routine_progress_line("", msg):
		return false
	var tag := player_tag.strip_edges().to_upper()
	if tag.is_empty():
		tag = _live_player_tag()
	if _is_routine_ai_title(msg) and not _mentions_player(msg, "", tag):
		return false
	if ("Investment complete" in msg or "Infrastructure Complete" in msg) and not _mentions_player(msg, "", tag):
		return false
	return true


static func _is_routine_progress_line(title: String, body: String) -> bool:
	var blob := "%s %s" % [title, body]
	if "infra project ~" in blob:
		return true
	if "Road spine ~" in blob:
		return false
	if blob.find("% complete (ETA") >= 0 and "infra" in blob.to_lower():
		return true
	return false


static func _is_routine_ai_title(title: String) -> bool:
	var t := title.strip_edges()
	if t.begins_with("Investment Started"):
		return true
	if t.begins_with("Infrastructure Complete"):
		return true
	if t.begins_with("Investment complete"):
		return true
	if t.begins_with("Doctrine Change"):
		return true
	if t.begins_with("Research Complete"):
		return true
	if t.begins_with("Officer Training"):
		return true
	if t.begins_with("Training Excellence") or t.begins_with("Training Warning") or t.begins_with("Training Crisis"):
		return true
	return false


static func _mentions_player(title: String, body: String, player_tag: String) -> bool:
	var tag := player_tag.strip_edges().to_upper()
	if tag.is_empty():
		return false
	var blob := ("%s %s" % [title, body]).to_upper()
	if blob.find(tag) >= 0:
		return true
	var pretty := _nation_display(tag).to_upper()
	if pretty.length() >= 4 and blob.find(pretty) >= 0:
		return true
	return false


static func _looks_like_other_nation(title: String, body: String, player_tag: String) -> bool:
	var blob := ("%s %s" % [title, body]).to_upper()
	var majors: PackedStringArray = ["USA", "SOV", "GER", "ENG", "FRA", "JAP", "ITA", "CHN", "CHI", "POL", "RUS"]
	for m in majors:
		if m == player_tag:
			continue
		if blob.find(m) >= 0:
			return true
	return false


static func _live_player_tag() -> String:
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		return str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	return ""


static func _nation_display(tag: String) -> String:
	match tag:
		"GER":
			return "Germany"
		"FRA":
			return "France"
		"ENG":
			return "United Kingdom"
		"USA":
			return "United States"
		"SOV", "RUS":
			return "Soviet"
		"ITA":
			return "Italy"
		"JAP":
			return "Japan"
		"POL":
			return "Poland"
		"CHI", "CHN":
			return "China"
		_:
			return tag
