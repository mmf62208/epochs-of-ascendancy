# scripts/core/HistoryBriefingDomain.gd
## Pure 1936 history-briefing rules. No node access. No sim writes.
class_name HistoryBriefingDomain
extends RefCounted

const CFG_PATH := "user://first_session.cfg"
const CFG_SECTION := "briefing"
const CFG_KEY := "show_on_new_campaigns"
const ENV_KEY := "EOA_BRIEFING"
const MAP_NOTE := "Some 1936 borders (Manchuria, Ethiopia, Istria and Fiume, Malta, Danzig) are being corrected."
const SUPPORTED: PackedStringArray = ["GER", "JAP", "ITA", "ENG"]
const QA_ENVS: PackedStringArray = [
	"EOA_SKIP_TITLE",
	"EOA_UNIT_ORDER_QA",
	"EOA_UI_SMOKE",
	"EOA_YEAR_MULTI_AI",
	"EOA_RUN_50_TURN_SIM",
	"EOA_RUN_LONG_SIM",
	"EOA_HEADLESS_EVIDENCE",
	"EOA_FAST_TEST",
	"EOA_TEST_SAVE_LOAD",
	"EOA_RUN_SIM_CYCLES",
]


static func path_for(tag: String) -> String:
	var t := str(tag).strip_edges().to_upper()
	if not _supported(t):
		return ""
	return "res://data/briefing/1936_%s.json" % t


static func load_doc(tag: String) -> Dictionary:
	var path := path_for(tag)
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		return parsed
	return {}


static func is_enabled() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return true
	if not cfg.has_section(CFG_SECTION):
		return true
	return bool(cfg.get_value(CFG_SECTION, CFG_KEY, true))


## Load, set only [briefing], save. The [guide] section is left as it was.
static func set_enabled(on: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)
	cfg.set_value(CFG_SECTION, CFG_KEY, on)
	cfg.save(CFG_PATH)


static func env_briefing() -> int:
	var raw := OS.get_environment(ENV_KEY).strip_edges()
	if raw == "1":
		return 1
	if raw == "0":
		return 0
	return -1


## Snapshot keys headless, qa_run, and show_on_new_campaigns win over live detection.
## EOA_BRIEFING=0 is always off. EOA_BRIEFING=1 skips headless, QA, and the toggle,
## and still requires 1936, a supported tag, a closed title, a world map, and a new game.
## Saves on disk do not hide it. Unsupported tags and other years stay silent.
static func should_show(snapshot: Dictionary) -> bool:
	if env_briefing() == 0:
		return false
	if bool(snapshot.get("loaded_save", false)):
		return false
	if bool(snapshot.get("campaign_end_open", false)):
		return false
	if int(snapshot.get("start_year", 0)) != 1936:
		return false
	var tag := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	if not _supported(tag):
		return false
	if not bool(snapshot.get("title_closed", false)):
		return false
	if not bool(snapshot.get("world_map_present", false)):
		return false
	if env_briefing() == 1:
		return true
	if _headless(snapshot):
		return false
	if _qa(snapshot):
		return false
	if not _toggle(snapshot):
		return false
	return true


static func _supported(tag: String) -> bool:
	return SUPPORTED.has(tag)


static func _toggle(snapshot: Dictionary) -> bool:
	if snapshot.has("show_on_new_campaigns"):
		return bool(snapshot.get("show_on_new_campaigns", true))
	return is_enabled()


static func _headless(snapshot: Dictionary) -> bool:
	if snapshot.has("headless"):
		return bool(snapshot.get("headless", false))
	if DisplayServer.get_name() == "headless":
		return true
	if OS.has_feature("dedicated_server"):
		return true
	return false


static func _qa(snapshot: Dictionary) -> bool:
	if snapshot.has("qa_run"):
		return bool(snapshot.get("qa_run", false))
	if _headless(snapshot):
		return true
	for k in QA_ENVS:
		if OS.get_environment(k).strip_edges() == "1":
			return true
	if not OS.get_environment("EOA_PLAYER_TAG").strip_edges().is_empty():
		return true
	var year := OS.get_environment("EOA_START_YEAR").strip_edges()
	if year == "1918" or year == "1936" or year == "2026":
		return true
	return false
