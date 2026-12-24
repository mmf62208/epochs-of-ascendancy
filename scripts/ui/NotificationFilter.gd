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
	if is_foreign_world_notice(msg, player_tag):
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


## T0-1: foreign AI construction / supply notices must not reach the human player.
## Returns true when a simple toast is about another nation's business:
##   "Infrastructure project complete in Bas-Rhin -> level 5" (province owner != player)
##   "Supply · Berlin → Baden-Baden · ..." (corridor endpoints not player-owned)
##   "English Channel Zone choke flagged" (choke not owned/controlled by player)
static func is_foreign_world_notice(message: String, player_tag: String = "") -> bool:
	var msg := message.strip_edges()
	if msg.is_empty():
		return false
	var tag := player_tag.strip_edges().to_upper()
	if tag.is_empty():
		tag = _live_player_tag()
	if tag.is_empty():
		return false
	for prefix in ["Infrastructure project complete in ", "Infrastructure investment started in ", "Infrastructure project cancelled in ", "Road spine complete in "]:
		if msg.begins_with(prefix):
			var rest := msg.substr(prefix.length())
			var pname := rest
			for sep in [" -> ", " - ETA", " (spent", " · "]:
				var idx := pname.find(sep)
				if idx >= 0:
					pname = pname.substr(0, idx)
			pname = pname.strip_edges().trim_suffix(".")
			return _province_is_foreign_by_name(pname, tag)
	if msg.begins_with("Supply · "):
		var route := msg.substr("Supply · ".length())
		var hop_idx := route.find(" · ")
		if hop_idx >= 0:
			route = route.substr(0, hop_idx)
		var ends := route.split("→")
		if ends.size() < 2:
			ends = route.split("->")
		if ends.size() < 2:
			return false
		var any_found := false
		for e in ends:
			var owners := _province_tags_by_name(str(e).strip_edges())
			if owners.is_empty():
				continue
			any_found = true
			if tag in owners:
				return false
		return any_found
	if msg.ends_with("choke flagged") or msg.find("choke flagged (") >= 0:
		var cname := msg
		var ci := cname.find("choke flagged")
		cname = cname.substr(0, ci).strip_edges()
		var dot := cname.rfind(" · ")
		if dot >= 0:
			cname = cname.substr(dot + 3).strip_edges()
		# Sea chokes are usually unowned: an unowned choke is nobody's notice,
		# so it is foreign unless the player owns/controls it.
		var owners := _province_tags_by_name(cname)
		if owners.is_empty():
			return _province_name_exists(cname)
		return tag not in owners
	return false


static func _province_name_exists(pname: String) -> bool:
	var want := pname.strip_edges()
	if want.is_empty() or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_all_provinces"):
		return false
	var all_v: Variant = MapManager.call("get_all_provinces")
	if not (all_v is Dictionary):
		return false
	for p in (all_v as Dictionary).values():
		if p != null and "name" in p and str(p.name).strip_edges() == want:
			return true
	return false


static func _province_tags_by_name(pname: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var want := pname.strip_edges()
	if want.is_empty() or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_all_provinces"):
		return out
	var all_v: Variant = MapManager.call("get_all_provinces")
	if not (all_v is Dictionary):
		return out
	var all: Dictionary = all_v
	for pid_v in all.keys():
		var p: Variant = all[pid_v]
		if p == null or not ("name" in p):
			continue
		var raw := str(p.name).strip_edges()
		var shown := raw
		if raw == "RUS West":
			shown = "Western Russia"
		if raw != want and shown != want:
			continue
		for field in ["owner_tag", "controller_tag"]:
			if field in p:
				var t := str(p.get(field)).strip_edges().to_upper()
				if not t.is_empty() and t not in out:
					out.append(t)
	return out


static func _province_is_foreign_by_name(pname: String, player_tag: String) -> bool:
	var owners := _province_tags_by_name(pname)
	if owners.is_empty():
		return false
	return player_tag not in owners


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
