# scripts/core/FirstSessionWalkthroughDomain.gd
## Pure Option-1 4-core first-session walkthrough. No node access. Headless-testable.
## Spec lives in data/tutorial/first_session_walkthrough_4core.json — never the GER 12-step file.
class_name FirstSessionWalkthroughDomain
extends RefCounted

const SPEC_PATH := "res://data/tutorial/first_session_walkthrough_4core.json"
const GER_GUIDE_PATH := "res://data/tutorial/first_session_1936.json"
const GER_GUIDE_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const CFG_PATH := "user://first_session.cfg"
const CFG_SECTION := "walkthrough_4core"
const ENV_KEY := "EOA_WALKTHROUGH_4CORE"
const STEP_COUNT := 5
const STEP_IDS: PackedStringArray = [
	"unit_order",
	"factory_production",
	"first_tech",
	"assign_agent",
	"unpause_save",
]
const KNOWN_ATOMS: PackedStringArray = [
	"walkthrough_active",
	"unit_ordered",
	"factory_assigned",
	"research_started",
	"agent_selected",
	"agent_assigned",
	"clock_unpaused",
	"own_unit_card_visible",
	"production_panel_visible",
	"agent_screen_visible",
	"cue:order_move",
	"cue:order_attack",
	"cue:save_ok",
]

static var _spec_cache: Dictionary = {}
static var _spec_loaded: bool = false


static func reset_for_test() -> void:
	_spec_cache = {}
	_spec_loaded = false


static func spec() -> Dictionary:
	if _spec_loaded:
		return _spec_cache
	_spec_loaded = true
	_spec_cache = {}
	if not FileAccess.file_exists(SPEC_PATH):
		return _spec_cache
	var f := FileAccess.open(SPEC_PATH, FileAccess.READ)
	if f == null:
		return _spec_cache
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		_spec_cache = parsed
	return _spec_cache


static func steps() -> Array:
	var raw: Variant = spec().get("steps", [])
	if raw is Array:
		return raw
	return []


static func step_ids() -> PackedStringArray:
	return STEP_IDS


static func empty_progress() -> Dictionary:
	return {
		"answered": false,
		"enabled": false,
		"completed": false,
		"done_steps": [],
		"skipped_steps": [],
		"version": 1,
	}


static func env_walkthrough() -> int:
	var raw := OS.get_environment(ENV_KEY).strip_edges()
	if raw == "1":
		return 1
	if raw == "0":
		return 0
	return -1


## Headless / QA / AI-vs-AI must not auto-start (zero seed impact).
static func is_suppressed(snapshot: Dictionary = {}) -> bool:
	if env_walkthrough() == 1:
		return false
	if env_walkthrough() == 0:
		return true
	if TutorialGuideDomain.is_headless_runtime(snapshot):
		return true
	if TutorialGuideDomain.is_qa_or_harness(snapshot):
		return true
	return false


static func should_auto_start(snapshot: Dictionary, progress: Dictionary) -> bool:
	if is_suppressed(snapshot):
		return false
	if bool(snapshot.get("loaded_save", false)):
		return false
	if bool(snapshot.get("title_open", false)) or not bool(snapshot.get("title_closed", false)):
		return false
	if bool(snapshot.get("loading_overlay", false)):
		return false
	if bool(snapshot.get("campaign_end_open", false)):
		return false
	if not bool(snapshot.get("world_map_present", false)):
		return false
	if bool(progress.get("completed", false)):
		return false
	if not bool(progress.get("enabled", false)):
		return false
	# Compact 4-core card is Germany-only. Italy/Japan dad-build keep their
	# own 9/7-step specs; leftover 4C enabled from a GER session must not steal
	# `_handoff_after_briefing` / `_eval_now`.
	var tag := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	if not tag.is_empty() and tag != "GER":
		return false
	return true


static func load_cfg() -> Dictionary:
	var out := empty_progress()
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return out
	if not cfg.has_section(CFG_SECTION):
		return out
	out["answered"] = bool(cfg.get_value(CFG_SECTION, "answered", false))
	out["enabled"] = bool(cfg.get_value(CFG_SECTION, "enabled", false))
	out["completed"] = bool(cfg.get_value(CFG_SECTION, "completed", false))
	out["version"] = int(cfg.get_value(CFG_SECTION, "version", 1))
	out["done_steps"] = _as_string_array(cfg.get_value(CFG_SECTION, "done_steps", []))
	out["skipped_steps"] = _as_string_array(cfg.get_value(CFG_SECTION, "skipped_steps", []))
	return out


static func save_cfg(progress: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)
	cfg.set_value(CFG_SECTION, "answered", bool(progress.get("answered", false)))
	cfg.set_value(CFG_SECTION, "enabled", bool(progress.get("enabled", false)))
	cfg.set_value(CFG_SECTION, "completed", bool(progress.get("completed", false)))
	cfg.set_value(CFG_SECTION, "version", int(progress.get("version", 1)))
	cfg.set_value(CFG_SECTION, "done_steps", PackedStringArray(_as_string_array(progress.get("done_steps", []))))
	cfg.set_value(CFG_SECTION, "skipped_steps", PackedStringArray(_as_string_array(progress.get("skipped_steps", []))))
	cfg.save(CFG_PATH)


static func mark_enabled(progress: Dictionary) -> Dictionary:
	var out := progress.duplicate(true)
	out["answered"] = true
	out["enabled"] = true
	out["completed"] = false
	out["done_steps"] = []
	out["skipped_steps"] = []
	return out


static func mark_dismissed(progress: Dictionary) -> Dictionary:
	var out := progress.duplicate(true)
	out["answered"] = true
	out["enabled"] = false
	out["completed"] = true
	return out


static func mark_step_done(progress: Dictionary, step_id: String, skipped: bool = false) -> Dictionary:
	var out := progress.duplicate(true)
	var done: Array = _as_string_array(out.get("done_steps", []))
	var skipped_ids: Array = _as_string_array(out.get("skipped_steps", []))
	var sid := step_id.strip_edges()
	if sid.is_empty():
		return out
	if not done.has(sid):
		done.append(sid)
	if skipped and not skipped_ids.has(sid):
		skipped_ids.append(sid)
	out["done_steps"] = done
	out["skipped_steps"] = skipped_ids
	if _all_steps_done(done):
		out["completed"] = true
		out["enabled"] = false
	return out


static func germany_guide_md5() -> String:
	if not FileAccess.file_exists(GER_GUIDE_PATH):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(FileAccess.get_file_as_bytes(GER_GUIDE_PATH))
	return ctx.finish().hex_encode()


static func germany_guide_md5_ok() -> bool:
	return germany_guide_md5() == GER_GUIDE_MD5


static func evaluate(snapshot: Dictionary, progress: Dictionary) -> Dictionary:
	var hidden := _hidden_result()
	if bool(snapshot.get("campaign_end_open", false)):
		return hidden
	if bool(snapshot.get("title_open", false)):
		return hidden
	if bool(snapshot.get("loading_overlay", false)):
		return hidden
	if not bool(snapshot.get("title_closed", snapshot.get("world_map_present", false))):
		return hidden
	if bool(snapshot.get("loaded_save", false)):
		return hidden
	if not bool(progress.get("enabled", false)) and env_walkthrough() != 1:
		return hidden
	if bool(progress.get("completed", false)):
		return hidden
	var rows: Array = steps()
	if rows.is_empty():
		return hidden
	var done: Array = _as_string_array(progress.get("done_steps", []))
	if _all_steps_done(done):
		return hidden
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var step: Dictionary = raw
		var sid := str(step.get("id", ""))
		if sid.is_empty() or done.has(sid):
			continue
		var complete := str(step.get("complete", "")).strip_edges()
		if not complete.is_empty() and _pred(complete, snapshot, progress, done):
			return _card_result(step, snapshot, "done")
		var trigger := str(step.get("trigger", "")).strip_edges()
		var trig_ok := trigger.is_empty() or _pred(trigger, snapshot, progress, done)
		if not trig_ok:
			continue
		return _card_result(step, snapshot, "active")
	return hidden


static func _all_steps_done(done: Array) -> bool:
	for sid in STEP_IDS:
		if not done.has(str(sid)):
			return false
	return true


static func _hidden_result() -> Dictionary:
	return {
		"visible": false,
		"step_id": "",
		"n": 0,
		"kind": "",
		"state": "hidden",
		"title": "",
		"body": "",
		"status_text": "",
		"category": "",
		"accent": "cyan",
		"keys": [],
		"spotlight": false,
		"target": {},
		"show_skip_step": false,
		"step_total": STEP_COUNT,
		"p1_anchor": "bottom_right",
	}


static func _card_result(step: Dictionary, snapshot: Dictionary, state: String) -> Dictionary:
	var sid := str(step.get("id", ""))
	var title := str(step.get("title", ""))
	var body := str(step.get("body", ""))
	var status := str(step.get("status", ""))
	var accent := str(step.get("accent", "cyan"))
	if state == "done":
		accent = "success"
		title = str(step.get("done_title", title))
		body = str(step.get("done_body", body))
		status = ""
	elif sid == "unpause_save":
		var unpaused := bool(snapshot.get("clock_unpaused", false))
		var saved := bool(snapshot.get("cue_save_ok", false))
		if not unpaused:
			status = "Waiting: unpause (Space)"
		elif not saved:
			status = "Waiting: save (Ctrl+S)"
	var keys: Array = []
	var raw_keys: Variant = step.get("keys", [])
	if raw_keys is Array:
		for k in raw_keys:
			keys.append(str(k))
	return {
		"visible": true,
		"step_id": sid,
		"n": int(step.get("n", 0)),
		"kind": str(step.get("kind", "action")),
		"state": state,
		"title": title,
		"body": body,
		"status_text": status,
		"category": str(step.get("category", "")),
		"accent": accent,
		"keys": keys,
		"spotlight": false,
		"target": step.get("target", {}) if state != "done" else {},
		"show_skip_step": true,
		"step_total": STEP_COUNT,
		"p1_anchor": str(step.get("p1_anchor", "bottom_right")),
	}


static func _pred(expr: String, snapshot: Dictionary, progress: Dictionary, done: Array) -> bool:
	var e := expr.strip_edges()
	if e.is_empty():
		return true
	var or_parts := e.split(" OR ", false)
	if or_parts.size() > 1:
		for part in or_parts:
			if _pred(str(part), snapshot, progress, done):
				return true
		return false
	var and_parts := e.split(" AND ", false)
	if and_parts.size() > 1:
		for part in and_parts:
			if not _pred(str(part), snapshot, progress, done):
				return false
		return true
	return _atom(e, snapshot, progress, done)


static func _atom(atom: String, snapshot: Dictionary, _progress: Dictionary, done: Array) -> bool:
	var a := atom.strip_edges()
	if a.begins_with("NOT "):
		return not _atom(a.substr(4).strip_edges(), snapshot, _progress, done)
	if a.begins_with("step_done:"):
		return done.has(a.substr("step_done:".length()))
	if a.begins_with("cue:"):
		var cue := a.substr("cue:".length())
		return bool(snapshot.get("cue_%s" % cue, false))
	match a:
		"walkthrough_active":
			return bool(snapshot.get("walkthrough_active", false)) or env_walkthrough() == 1
		"unit_ordered":
			return bool(snapshot.get("unit_ordered", false))
		"factory_assigned":
			return bool(snapshot.get("factory_assigned", false))
		"research_started":
			return bool(snapshot.get("research_started", false))
		"agent_selected":
			return bool(snapshot.get("agent_selected", false))
		"agent_assigned":
			return bool(snapshot.get("agent_assigned", false))
		"clock_unpaused":
			return bool(snapshot.get("clock_unpaused", false))
		"own_unit_card_visible":
			return bool(snapshot.get("own_unit_card_visible", false))
		"production_panel_visible":
			return bool(snapshot.get("production_panel_visible", false))
		"agent_screen_visible":
			return bool(snapshot.get("agent_screen_visible", false))
		_:
			return bool(snapshot.get(a, false))


static func _as_string_array(raw: Variant) -> Array:
	var out: Array = []
	if raw is PackedStringArray:
		for s in raw:
			out.append(str(s))
		return out
	if raw is Array:
		for s in raw:
			out.append(str(s))
	return out
