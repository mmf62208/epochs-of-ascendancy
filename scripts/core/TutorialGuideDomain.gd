# scripts/core/TutorialGuideDomain.gd
## Pure first-session guide step machine. No node access. Headless-testable.
class_name TutorialGuideDomain
extends RefCounted

const SPEC_PATH := "res://data/tutorial/first_session_1936.json"
const JAP_SPEC_PATH := "res://data/tutorial/first_session_1936_jap.json"
const ITA_SPEC_PATH := "res://data/tutorial/first_session_1936_ita.json"
## Dad-build nations that open the guide on a fresh 1936 start. Germany still prompts.
const DAD_AUTOSTART_TAGS: PackedStringArray = ["JAP", "ITA"]
const CFG_PATH := "user://first_session.cfg"
const CFG_SECTION := "guide"
const ENV_KEY := "EOA_TUTORIAL"
const DEFAULT_TARGET := "POL"
const DEFAULT_TARGET_NAME := "Poland"
const STEP_COUNT := 12
const SAVE_FALLBACK_MINUTES := 15.0
const FIGHT_WAIT_BODY := "Move a division onto the border with Poland"
## Presented copy only. The JSON chip is a label, not a button (TutorialCard).
const DECLARE_CARD_BODY := "The clock is paused because your claim is ready. The guide stopped time on purpose; this is not a freeze. Press 1x or Space to resume. The line on this card is a reminder, not a button. Click a Polish province and press Declare war on Poland in the province panel, or use Dipl. Declaring does not move troops."
const JUSTIFY_WAIT_CARD_BODY := "Justifying takes 14 days. Unpause and let the clock run. When the claim is ready, the guide pauses the clock on purpose so you can declare. The guide pauses the game for you when it is ready."
const WAR_SKIP_TITLE := "You are at war with %s"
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
const KNOWN_ATOMS: PackedStringArray = [
	"guide_active",
	"day_advanced_then_paused",
	"map_mode_changed",
	"inspector_visible",
	"own_unit_card_visible",
	"production_panel_visible",
	"not_at_war_with_target",
	"no_player_justify",
	"player_has_justify_any",
	"already_at_war_or_justifying",
	"player_justify_ready_for_target",
	"at_war_with_target",
	"player_unit_adjacent_enemy",
	"battle_started_player",
	"captured_chinese_province",
	"press_next",
	"press_got_it",
	"player_under_attack",
]

static var _spec_cache: Dictionary = {}
static var _spec_loaded: bool = false
static var _spec_by_path: Dictionary = {}
static var _spec_fail: Dictionary = {}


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
		_spec_by_path[SPEC_PATH] = parsed
	return _spec_cache


static func spec_for(tag: String, dad_build: bool) -> Dictionary:
	var t := str(tag).strip_edges().to_upper()
	if t == "JAP" and dad_build:
		return _load_spec_loud(JAP_SPEC_PATH)
	if t == "ITA" and dad_build:
		return _load_spec_loud(ITA_SPEC_PATH)
	# Dad build: Germany, Italy, and Japan each keep their own spec. Anyone else
	# has none. Switch off still returns the Germany spec for every tag, which
	# has_guide_for then filters by player_tag.
	if dad_build and t != "GER":
		return {}
	return spec()


static func has_guide_for(tag: String, dad_build: bool) -> bool:
	var t := str(tag).strip_edges().to_upper()
	if t.is_empty():
		return false
	var s := spec_for(t, dad_build)
	if s.is_empty():
		return false
	var scenario: Variant = s.get("scenario", {})
	if not (scenario is Dictionary):
		return false
	return str((scenario as Dictionary).get("player_tag", "")).strip_edges().to_upper() == t


static func steps() -> Array:
	var raw: Variant = spec().get("steps", [])
	if raw is Array:
		return raw
	return []


static func steps_for(tag: String, dad_build: bool) -> Array:
	var raw: Variant = spec_for(tag, dad_build).get("steps", [])
	if raw is Array:
		return raw
	return []


static func step_by_id(step_id: String) -> Dictionary:
	for raw in steps():
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == step_id:
			return raw
	return {}


## Empty string when doc is valid. Otherwise the problem (with path prefix when given) and push_error.
static func schema_error(doc: Variant, path: String = "") -> String:
	var problem := _spec_schema_problem(doc)
	if problem.is_empty():
		return ""
	var msg := problem if path.is_empty() else "%s: %s" % [path, problem]
	push_error(msg)
	return msg


static func dad_autostart_progress(snapshot: Dictionary, progress: Dictionary) -> Dictionary:
	var out := progress.duplicate(true)
	if not bool(snapshot.get("dad_build", false)):
		return out
	var tag := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	if not DAD_AUTOSTART_TAGS.has(tag):
		return out
	if not has_guide_for(tag, true):
		return out
	if bool(snapshot.get("loaded_save", false)):
		return out
	if bool(out.get("completed", false)):
		return out
	if bool(out.get("answered", false)):
		return out
	if env_tutorial() == 0:
		return out
	out["answered"] = true
	out["enabled"] = true
	return out


static func reset_for_test() -> void:
	_spec_cache = {}
	_spec_loaded = false
	_spec_by_path = {}
	_spec_fail = {}


static func empty_progress() -> Dictionary:
	return {
		"answered": false,
		"enabled": false,
		"completed": false,
		"done_steps": [],
		"skipped_steps": [],
		"version": 1,
		"reshow_welcome": false,
		"target_tag": DEFAULT_TARGET,
	}


static func env_tutorial() -> int:
	var raw := OS.get_environment(ENV_KEY).strip_edges()
	if raw == "1":
		return 1
	if raw == "0":
		return 0
	return -1


static func is_headless_runtime(snapshot: Dictionary = {}) -> bool:
	if snapshot.has("headless"):
		return bool(snapshot.get("headless", false))
	if DisplayServer.get_name() == "headless":
		return true
	if OS.has_feature("dedicated_server"):
		return true
	return false


static func is_qa_or_harness(snapshot: Dictionary = {}) -> bool:
	if snapshot.has("qa_run"):
		return bool(snapshot.get("qa_run", false))
	if is_headless_runtime(snapshot):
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


static func user_has_saves(snapshot: Dictionary = {}) -> bool:
	if snapshot.has("has_saves"):
		return bool(snapshot.get("has_saves", false))
	var dir := DirAccess.open("user://saves")
	if dir == null:
		return false
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir():
			var lower := name.to_lower()
			if lower.ends_with(".json") or lower.ends_with(".save") or lower.ends_with(".tres"):
				dir.list_dir_end()
				return true
		name = dir.get_next()
	dir.list_dir_end()
	return false


static func should_show_prompt(snapshot: Dictionary, progress: Dictionary) -> bool:
	if env_tutorial() == 1:
		return false
	if env_tutorial() == 0:
		return false
	if bool(progress.get("answered", false)):
		return false
	if bool(snapshot.get("loaded_save", false)):
		return false
	if not bool(snapshot.get("title_closed", false)):
		return false
	if not bool(snapshot.get("world_map_present", false)):
		return false
	if bool(snapshot.get("campaign_end_open", false)):
		return false
	if is_headless_runtime(snapshot):
		return false
	if is_qa_or_harness(snapshot) and env_tutorial() != 1:
		return false
	if user_has_saves(snapshot):
		return false
	var tag := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	var year := int(snapshot.get("start_year", 0))
	var dad := bool(snapshot.get("dad_build", false))
	var spec := spec_for(tag, dad)
	if spec.is_empty():
		return false
	var scenario: Dictionary = {}
	var scenario_v: Variant = spec.get("scenario", {})
	if scenario_v is Dictionary:
		scenario = scenario_v
	if bool(scenario.get("dad_build_only", false)):
		return false
	var spec_tag := str(scenario.get("player_tag", "")).strip_edges().to_upper()
	var spec_year := int(scenario.get("start_year", 0))
	if tag != spec_tag or year != spec_year:
		return false
	return true


static func should_auto_start(snapshot: Dictionary, progress: Dictionary) -> bool:
	if bool(snapshot.get("loaded_save", false)):
		return false
	if bool(snapshot.get("title_open", false)) or not bool(snapshot.get("title_closed", false)):
		return false
	if not bool(snapshot.get("world_map_present", false)):
		return false
	if bool(snapshot.get("campaign_end_open", false)):
		return false
	if env_tutorial() == 0:
		return false
	var auto_tag := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	var auto_dad := bool(snapshot.get("dad_build", false))
	if auto_dad and DAD_AUTOSTART_TAGS.has(auto_tag) and spec_for(auto_tag, true).is_empty():
		return false
	if env_tutorial() == 1:
		return true
	if is_qa_or_harness(snapshot):
		return false
	if is_headless_runtime(snapshot):
		return false
	if not bool(progress.get("enabled", false)):
		return false
	if bool(progress.get("completed", false)):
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


static func mark_answered(progress: Dictionary, enabled: bool) -> Dictionary:
	var out := progress.duplicate(true)
	out["answered"] = true
	out["enabled"] = enabled
	if not enabled:
		out["completed"] = bool(out.get("completed", false))
	return out


static func reset_for_replay(progress: Dictionary) -> Dictionary:
	var out := progress.duplicate(true)
	out["enabled"] = true
	out["completed"] = false
	out["done_steps"] = []
	out["skipped_steps"] = []
	out["reshow_welcome"] = true
	out["target_tag"] = DEFAULT_TARGET
	if not bool(out.get("answered", false)):
		out["answered"] = true
	return out


static func evaluate(snapshot: Dictionary, progress: Dictionary) -> Dictionary:
	var hidden := _hidden_result()
	if bool(snapshot.get("campaign_end_open", false)):
		return hidden
	if bool(snapshot.get("title_open", false)):
		return hidden
	if not bool(snapshot.get("title_closed", snapshot.get("world_map_present", false))):
		return hidden
	if not bool(snapshot.get("world_map_present", false)):
		return hidden
	if bool(snapshot.get("loaded_save", false)):
		return hidden
	if not should_auto_start(snapshot, progress) and env_tutorial() != 1:
		if not bool(progress.get("enabled", false)):
			return hidden
	if env_tutorial() == 0:
		return hidden
	if not bool(progress.get("enabled", false)) and env_tutorial() != 1:
		return hidden
	var player := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	var dad := bool(snapshot.get("dad_build", false))
	# Switch-off still uses the Germany JSON for every tag (FRA auto-skip, etc.).
	# Dad-build: only GER/ITA/JAP have a spec — never present GER copy for ITA.
	if dad and not has_guide_for(player, dad):
		return hidden
	var spec := spec_for(player, dad)
	var rows: Array = []
	var raw_steps: Variant = spec.get("steps", [])
	if raw_steps is Array:
		rows = raw_steps
	if rows.is_empty():
		return hidden
	var done: Array = _as_string_array(progress.get("done_steps", []))
	var reshow_welcome := bool(progress.get("reshow_welcome", false))
	var prev_done := true
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var step: Dictionary = raw
		var sid := str(step.get("id", ""))
		if sid.is_empty():
			continue
		var already := done.has(sid)
		if sid == "welcome" and reshow_welcome:
			already = false
		if already:
			continue
		var trigger := str(step.get("trigger", "")).strip_edges()
		var complete := str(step.get("complete", "")).strip_edges()
		if not complete.is_empty() and _pred(complete, snapshot, progress, done):
			return _stamp_total(_card_result(step, snapshot, "done", "", true), rows)
		var skip_if := str(step.get("skip_if", "")).strip_edges()
		var war_sid := sid == "justify" or sid == "justify_wait" or sid == "declare"
		if war_sid and not _spec_has_war_steps_for_player(spec, player):
			return _stamp_total(_auto_skip_result(step, snapshot, progress, done), rows)
		if not skip_if.is_empty() and _pred(skip_if, snapshot, progress, done):
			return _stamp_total(_auto_skip_result(step, snapshot, progress, done), rows)
		var trig_ok := trigger.is_empty() or _pred(trigger, snapshot, progress, done)
		# GER: skip fight to save only when the fight trigger is still false.
		# JAP dad: fight's trigger is just step_done:declare, so also skip when
		# the 15-minute save fallback is due (Skip step remains on the card).
		if sid == "fight" and float(snapshot.get("minutes_since_begin", 0.0)) >= SAVE_FALLBACK_MINUTES:
			if not trig_ok or (player == "JAP" and dad):
				continue
		# ITA dad: production is not a war gate. At 15 minutes the save trigger
		# is already true, so do not leave the player stuck on production.
		# Reaching this step means every earlier step is already done.
		if (
			sid == "production"
			and player == "ITA"
			and dad
			and float(snapshot.get("minutes_since_begin", 0.0)) >= SAVE_FALLBACK_MINUTES
		):
			continue
		if not trig_ok:
			if sid == "fight" and done.has("march"):
				return _stamp_total(_card_result(step, snapshot, "waiting", FIGHT_WAIT_BODY, false), rows)
			if prev_done:
				return _stamp_total(_card_result(step, snapshot, "waiting", "", false), rows)
			continue
		var state := "active"
		if str(step.get("kind", "")) == "wait":
			state = "waiting"
		return _stamp_total(_card_result(step, snapshot, state, "", false), rows)
	return hidden


## GER stays on STEP_COUNT. A shorter spec (the JAP dad guide) stamps its own total.
static func _stamp_total(result: Dictionary, rows: Array) -> Dictionary:
	var n := rows.size()
	if n > 0 and n != STEP_COUNT:
		result["step_total"] = n
	return result


static func fill_copy(text: String, snapshot: Dictionary) -> String:
	var name := str(snapshot.get("target_name", "")).strip_edges()
	if name.is_empty():
		name = DEFAULT_TARGET_NAME
	var out := text.replace("$target_name", name)
	out = out.replace("$target", name)
	if name != DEFAULT_TARGET_NAME:
		out = out.replace("a Polish province", "a %s province" % name)
		out = out.replace("Polish troops", "%s troops" % name)
		out = out.replace("Poland", name)
	return out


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
		"progress": {},
		"target": {},
		"done_title": "",
		"done_body": "",
		"auto_skip_ids": [],
		"show_dont_show_again": false,
		"show_skip_step": false,
	}


static func _card_result(
	step: Dictionary,
	snapshot: Dictionary,
	state: String,
	body_override: String,
	complete: bool
) -> Dictionary:
	var accent := str(step.get("accent", "cyan"))
	var sid := str(step.get("id", ""))
	var body := body_override
	if body.is_empty():
		if sid == "justify" and not bool(snapshot.get("inspector_on_target", false)):
			body = str(step.get("body_no_inspector", step.get("body", "")))
		else:
			body = str(step.get("body", ""))
	if state != "done" and body_override.is_empty():
		var card_body := str(step.get("card_body", ""))
		if not card_body.is_empty():
			body = card_body
		elif sid == "declare":
			body = DECLARE_CARD_BODY
		elif sid == "justify_wait":
			body = JUSTIFY_WAIT_CARD_BODY
	var title := str(step.get("title", ""))
	var done_title := str(step.get("done_title", ""))
	var done_body := str(step.get("done_body", ""))
	if state == "done":
		if not done_title.is_empty():
			title = done_title
		if not done_body.is_empty():
			body = done_body
		accent = "success"
	title = fill_copy(title, snapshot)
	body = fill_copy(body, snapshot)
	done_title = fill_copy(done_title, snapshot)
	done_body = fill_copy(done_body, snapshot)
	var status := str(step.get("status", ""))
	if state == "waiting" and status.is_empty() and not body_override.is_empty():
		status = "Waiting for you: " + body_override.to_lower()
	var status_color := ""
	var status_bold := false
	# AI attacks do not finish step 10. The card stays open and the status turns amber.
	if state != "done" and not complete:
		var hint: Variant = step.get("p1_hint_under_attack", {})
		if hint is Dictionary and not (hint as Dictionary).is_empty():
			var when := str((hint as Dictionary).get("when", "")).strip_edges()
			if when.is_empty() or _pred(when, snapshot, {}, []):
				var hint_status := str((hint as Dictionary).get("status", "")).strip_edges()
				if not hint_status.is_empty():
					status = hint_status
				if str((hint as Dictionary).get("accent_status", "")) == "warning":
					status_color = "#f2c94c"
					status_bold = true
	# JAP dad only. An empty-province siege needs Start battle again each day.
	# The flag is read from battle state by the guide. This does not write the sim.
	if (
		state != "done"
		and sid == "fight"
		and status_color.is_empty()
		and bool(snapshot.get("siege_daily_press", false))
		and str(snapshot.get("player_tag", "")).strip_edges().to_upper() == "JAP"
		and bool(snapshot.get("dad_build", false))
	):
		status = "Press Start battle again each day until you take it."
	var keys: Array = []
	var raw_keys: Variant = step.get("keys", [])
	if raw_keys is Array:
		for k in raw_keys:
			keys.append(fill_copy(str(k), snapshot))
	if sid == "declare" and state != "done":
		var kept_keys: Array = []
		for key_v in keys:
			var key_s := str(key_v)
			if key_s.begins_with("Declare war"):
				continue
			kept_keys.append(key_s)
		keys = kept_keys
	var progress_row := {}
	var spec_prog: Variant = step.get("progress", {})
	if spec_prog is Dictionary and not (spec_prog as Dictionary).is_empty():
		var total := int(snapshot.get("player_justify_days", 14))
		var left := int(snapshot.get("player_justify_days_left", total))
		var current := clampi(total - left, 0, total)
		var label_fmt := str((spec_prog as Dictionary).get("label", "%d of %d days"))
		progress_row = {
			"current": current,
			"total": total,
			"label": label_fmt % [current, total],
		}
	var kind := str(step.get("kind", "action"))
	return {
		"visible": true,
		"step_id": str(step.get("id", "")),
		"n": int(step.get("n", 0)),
		"kind": kind,
		"state": state,
		"title": title,
		"body": body,
		"status_text": fill_copy(status, snapshot),
		"category": str(step.get("category", "")),
		"accent": accent,
		"keys": keys,
		"spotlight": bool(step.get("spotlight", false)) and state != "done" and body_override.is_empty(),
		"progress": progress_row,
		"target": step.get("target", {}) if state != "waiting" or body_override.is_empty() else {},
		"done_title": done_title,
		"done_body": done_body,
		"auto_skip_ids": [],
		"show_dont_show_again": bool(step.get("show_dont_show_again", false)),
		"show_skip_step": kind == "action" or kind == "wait",
		"complete": complete,
		"status_color": status_color,
		"status_bold": status_bold,
		"p1_anchor": str(step.get("p1_anchor", "")),
		"p1_done_hold_s": float(step.get("p1_done_hold_s", 0.0)),
		"p1_target": step.get("p1_target", {}),
	}


static func _auto_skip_result(
	step: Dictionary,
	snapshot: Dictionary,
	_progress: Dictionary,
	_done: Array
) -> Dictionary:
	var sid := str(step.get("id", ""))
	var ids: Array = [sid]
	var at_war := bool(snapshot.get("at_war_any", false)) or bool(snapshot.get("at_war_with_target", false))
	var player := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	var dad := bool(snapshot.get("dad_build", false))
	var spec := spec_for(player, dad)
	var war_sid := sid == "justify" or sid == "justify_wait" or sid == "declare"
	if war_sid and (at_war or not _spec_has_war_steps_for_player(spec, player)):
		ids = ["justify", "justify_wait", "declare"]
	var enemy := str(snapshot.get("war_enemy_name", snapshot.get("target_name", DEFAULT_TARGET_NAME))).strip_edges()
	if enemy.is_empty():
		enemy = DEFAULT_TARGET_NAME
	var title := str(step.get("title", ""))
	var body := str(step.get("body", ""))
	if at_war:
		title = WAR_SKIP_TITLE % enemy
		body = ""
	var result := _card_result(step, snapshot, "auto_skip", "", true)
	result["auto_skip_ids"] = ids
	result["title"] = title
	result["body"] = body
	result["accent"] = "success"
	return result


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
	if a.begins_with("minutes_since_begin>="):
		var need := float(a.substr("minutes_since_begin>=".length()))
		return float(snapshot.get("minutes_since_begin", 0.0)) >= need
	match a:
		"guide_active":
			return bool(snapshot.get("guide_active", false)) or env_tutorial() == 1
		"day_advanced_then_paused":
			return bool(snapshot.get("day_advanced_then_paused", false))
		"map_mode_changed":
			return bool(snapshot.get("map_mode_changed", false))
		"inspector_visible":
			return bool(snapshot.get("inspector_visible", false))
		"own_unit_card_visible":
			return bool(snapshot.get("own_unit_card_visible", false))
		"production_panel_visible":
			return bool(snapshot.get("production_panel_visible", false))
		"not_at_war_with_target":
			return not bool(snapshot.get("at_war_with_target", false)) and not bool(snapshot.get("at_war_any", false))
		"no_player_justify":
			return not bool(snapshot.get("player_has_justify", false))
		"player_has_justify_any":
			return bool(snapshot.get("player_has_justify", false))
		"already_at_war_or_justifying":
			return bool(snapshot.get("at_war_any", false)) or bool(snapshot.get("at_war_with_target", false)) or bool(snapshot.get("player_has_justify", false))
		"player_justify_ready_for_target":
			return bool(snapshot.get("player_justify_ready", false))
		"at_war_with_target":
			return bool(snapshot.get("at_war_with_target", false))
		"player_unit_adjacent_enemy":
			return bool(snapshot.get("player_unit_adjacent_enemy", false))
		"battle_started_player":
			return bool(snapshot.get("battle_started_player", false))
		"press_next":
			return bool(snapshot.get("press_next", false))
		"press_got_it":
			return bool(snapshot.get("press_got_it", false))
		_:
			return bool(snapshot.get(a, false))


## True when pid was in the step-5 Chinese snapshot and its owner is now the player.
## Owner, not controller: a capture writes both, and the toast follows owner_tag.
static func player_holds_snapshotted_province(
	chinese_pids: Array,
	pid: int,
	owner_now: String,
	player: String
) -> bool:
	if pid <= 0:
		return false
	var owner := owner_now.strip_edges().to_upper()
	var who := player.strip_edges().to_upper()
	if owner.is_empty() or who.is_empty() or owner != who:
		return false
	for raw in chinese_pids:
		if int(raw) == pid:
			return true
	return false


static func string_ids(raw: Variant) -> Array:
	return _as_string_array(raw)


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


static func _load_spec_loud(path: String) -> Dictionary:
	if _spec_fail.has(path):
		return {}
	if _spec_by_path.has(path):
		var cached: Variant = _spec_by_path[path]
		if cached is Dictionary:
			return cached
		return {}
	if not FileAccess.file_exists(path):
		_spec_fail[path] = _loud_fail(path, "file missing")
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_spec_fail[path] = _loud_fail(path, "file unreadable")
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		_spec_fail[path] = _loud_fail(path, "invalid JSON")
		return {}
	var err := schema_error(parsed, path)
	if not err.is_empty():
		_spec_fail[path] = err
		return {}
	var doc: Dictionary = parsed
	_spec_by_path[path] = doc
	return doc


static func _loud_fail(path: String, problem: String) -> String:
	var msg := "%s: %s" % [path, problem]
	push_error(msg)
	return msg


static func _spec_has_war_steps_for_player(spec: Dictionary, player: String) -> bool:
	var scenario_v: Variant = spec.get("scenario", {})
	var spec_player := ""
	if scenario_v is Dictionary:
		spec_player = str((scenario_v as Dictionary).get("player_tag", "")).strip_edges().to_upper()
	if spec_player != player:
		return false
	var raw: Variant = spec.get("steps", [])
	if not (raw is Array):
		return false
	for item in raw as Array:
		if not (item is Dictionary):
			continue
		var sid := str((item as Dictionary).get("id", ""))
		if sid == "justify" or sid == "justify_wait" or sid == "declare":
			return true
	return false


static func _is_tag(raw: String) -> bool:
	var t := raw.strip_edges().to_upper()
	if t.length() != 3:
		return false
	for i in t.length():
		var code := t.unicode_at(i)
		if code < 65 or code > 90:
			return false
	return true


static func _spec_schema_problem(doc: Variant) -> String:
	if doc == null:
		return "invalid JSON"
	if not (doc is Dictionary):
		return "root is not an object"
	var d: Dictionary = doc
	if not d.has("version"):
		return "missing key 'version'"
	if typeof(d.get("version")) != TYPE_INT and typeof(d.get("version")) != TYPE_FLOAT:
		return "version is not a number"
	if not d.has("scenario"):
		return "missing key 'scenario'"
	var scenario_v: Variant = d["scenario"]
	if not (scenario_v is Dictionary):
		return "scenario is not an object"
	var scenario: Dictionary = scenario_v
	if not scenario.has("player_tag"):
		return "missing key 'player_tag'"
	if typeof(scenario.get("player_tag")) != TYPE_STRING:
		return "player_tag is not a string"
	var player_tag := str(scenario.get("player_tag", "")).strip_edges().to_upper()
	if not _is_tag(player_tag):
		return "player_tag '%s' is not a tag" % str(scenario.get("player_tag", ""))
	if not scenario.has("start_year"):
		return "missing key 'start_year'"
	var year_t: int = typeof(scenario.get("start_year"))
	if year_t != TYPE_INT and year_t != TYPE_FLOAT:
		return "start_year is not a number"
	if not scenario.has("default_target_tag"):
		return "missing key 'default_target_tag'"
	if typeof(scenario.get("default_target_tag")) != TYPE_STRING:
		return "default_target_tag is not a string"
	var target_tag := str(scenario.get("default_target_tag", "")).strip_edges().to_upper()
	if not _is_tag(target_tag):
		return "default_target_tag '%s' is not a tag" % str(scenario.get("default_target_tag", ""))
	if not d.has("steps"):
		return "missing key 'steps'"
	var steps_v: Variant = d["steps"]
	if not (steps_v is Array):
		return "steps is not an array"
	var rows: Array = steps_v
	if rows.is_empty():
		return "steps is empty"
	var seen: Array = []
	for raw in rows:
		if not (raw is Dictionary):
			return "step is not an object"
		var step: Dictionary = raw
		if not step.has("id") or typeof(step.get("id")) != TYPE_STRING:
			return "step id is not a string"
		var sid := str(step.get("id", "")).strip_edges()
		if sid.is_empty():
			return "step id is empty"
		if seen.has(sid):
			return "duplicate step id '%s'" % sid
		var pred_err := _step_predicate_error(step, seen)
		if not pred_err.is_empty():
			return pred_err
		seen.append(sid)
	return ""


static func _step_predicate_error(step: Dictionary, earlier_ids: Array) -> String:
	for key in ["trigger", "complete", "skip_if"]:
		if not step.has(key):
			continue
		if typeof(step.get(key)) != TYPE_STRING:
			return "step '%s' %s is not a string" % [str(step.get("id", "")), key]
		var expr := str(step.get(key, "")).strip_edges()
		if expr.is_empty():
			continue
		var atom_err := _expr_atom_error(expr, earlier_ids)
		if not atom_err.is_empty():
			return atom_err
	var hint_v: Variant = step.get("p1_hint_under_attack", {})
	if hint_v is Dictionary:
		var when := str((hint_v as Dictionary).get("when", "")).strip_edges()
		if not when.is_empty():
			var hint_err := _expr_atom_error(when, earlier_ids)
			if not hint_err.is_empty():
				return hint_err
	return ""


static func _expr_atom_error(expr: String, earlier_ids: Array) -> String:
	var e := expr.strip_edges()
	if e.is_empty():
		return ""
	var or_parts := e.split(" OR ", false)
	if or_parts.size() > 1:
		for part in or_parts:
			var err := _expr_atom_error(str(part), earlier_ids)
			if not err.is_empty():
				return err
		return ""
	var and_parts := e.split(" AND ", false)
	if and_parts.size() > 1:
		for part in and_parts:
			var err := _expr_atom_error(str(part), earlier_ids)
			if not err.is_empty():
				return err
		return ""
	return _atom_schema_error(e, earlier_ids)


static func _atom_schema_error(atom: String, earlier_ids: Array) -> String:
	var a := atom.strip_edges()
	if a.begins_with("NOT "):
		return _atom_schema_error(a.substr(4).strip_edges(), earlier_ids)
	if a.begins_with("step_done:"):
		var sid := a.substr("step_done:".length()).strip_edges()
		if sid.is_empty():
			return "unknown predicate atom '%s'" % a
		if not earlier_ids.has(sid):
			return "trigger names step id '%s' that does not exist earlier" % sid
		return ""
	if a.begins_with("cue:"):
		var cue := a.substr("cue:".length()).strip_edges()
		if cue.is_empty():
			return "unknown predicate atom '%s'" % a
		return ""
	if a.begins_with("minutes_since_begin>="):
		return ""
	if KNOWN_ATOMS.has(a):
		return ""
	return "unknown predicate atom '%s'" % a
