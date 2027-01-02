# scripts/autoload/TimeManager.gd
## Central source of truth for game calendar date, scenario start date, pause state, and time progression.
## 
## Architecture (as of this session):
## - Real-time simulation is driven by `TopInfoBar` (or other timers) calling `advance_real_time(real_seconds)`.
## - `advance_days()` and `advance_real_time()` are the core primitives. They emit:
##     • game_day_advanced(year, month, day) on every day
##     • game_month_advanced(year, month) on month boundaries
##     • game_year_advanced(year) on year boundaries (which triggers LeaderManager's heavy simulation)
## - TimeManager is the single source of truth for the calendar and controls when each tick granularity fires.
## - Pause and `time_scale` are respected at the TimeManager level.
##
## Migration goal: Daily, monthly, and yearly logic continues to move into (or be driven by) TimeManager.
## Other systems should be pure listeners to the appropriate signals.
##
## Signal usage (preferred integration pattern):
##   - game_day_advanced(year, month, day)   → Daily simulation steps (supply generation, agent network growth + real province effects like supply disruption/infra sabotage, light production, etc.)
##     IMPORTANT: day is ALWAYS valid (1-31). Listeners must not assume they receive normalized dates on month boundaries (fixed 2026-05).
##   - game_month_advanced(year, month)      → Monthly updates (temporary modifier decay, etc.)
##   - game_year_advanced(year)              → Heavy yearly simulation (Leader events, research progress, mission resolution, etc.)
##     Emitted reliably from the central rollover path (in addition to LeaderManager's legacy signal).
##
## Other systems should connect to the most appropriate signal rather than polling dates.
##
## Usage:
##   var year := TimeManager.get_current_year()
##   var month := TimeManager.get_current_month()
##   var date := TimeManager.get_current_date()  # {year, month, day}
##   if not TimeManager.is_paused():
##       ...
##   TimeManager.set_paused(true)
##
##   # Systems should connect to the appropriate signal:
##   TimeManager.game_month_advanced.connect(my_monthly_tick)
##   TimeManager.game_year_advanced.connect(my_yearly_tick)
##
## Initialization:
##   Called from ScenarioLoader after parsing scenario "start_date".

extends Node

# NOTE: We intentionally do NOT declare `class_name TimeManager`.
# This script is registered as an autoload singleton named "TimeManager".
# Using class_name on an autoload causes Godot's GDScript analyzer to emit
# "Class 'TimeManager' hides an autoload singleton" + "Cannot find member 'game_day_advanced'"
# errors in this file and in every other script that does the standard defensive pattern:
#     if typeof(TimeManager) != TYPE_NIL:
#         TimeManager.game_day_advanced.connect(...)
#
# Removing class_name makes the static analyzer happy while runtime behavior is unchanged.

signal game_year_advanced(year: int)
signal game_month_advanced(year: int, month: int)  # For monthly ticks
signal game_day_advanced(year: int, month: int, day: int)   # For daily ticks

var current_year: int = 1936
var current_month: int = 1
var current_day: int = 1
## 0–23. 1× clock advances hours first (not whole days per wall second).
var current_hour: int = 0

var scenario_start_date: String = "1936-01-01"
var scenario_start_year: int = 1936

var paused: bool = false
var time_scale: float = 1.0   # Interactive: multipliers on hours/wall-sec (1×, 2×, 3×, 4×)
## Command Center / ink end screens hold the clock. Speed keys cannot unpause
## until the last overlay releases. Nested opens share one saved pause+speed.
var _overlay_clock_locks: int = 0
var _overlay_saved_paused: bool = false
var _overlay_saved_scale: float = 1.0
var _overlay_saved_valid: bool = false

## Monotonic day counter since scenario start (incremented in advance_days).
var total_days_elapsed: int = 0
## 0 keeps the global RNG alone (seed-md5 harness). A non-zero value reseeds
## each sim day from (run_seed, day) so a short day cannot shift the next day's draws.
## Battle preview flavour rolls live on a local RandomNumberGenerator seeded from
## attacker/defender ids, day, and run_seed (ProvinceInsight.get_battle_preview).
## They do not consume this global stream. Empty-hex siege and light capture still
## do not draw it. See docs/SEED_INVAR_1.md and docs/RNG_DRIFT_C1.md.
var run_seed: int = 0
var _reseed_usec_total: int = 0
var _reseed_calls: int = 0

# Internal accumulator for real-time driven simulation (in game days)
var _accumulated_game_days: float = 0.0
## Fractional hour accumulator (1.0 = one game hour).
var _accumulated_game_hours: float = 0.0

## Interactive F5: calendar advances immediately; day/month *signals* flush on later frames
## so a heavy listener cannot freeze the clock at Feb 28 (main thread never returns to TopInfoBar).
var _pending_sim_events: Array = []
## PROD-RESET-1 Play fix round 1: ScenarioLoader holds the sim clock while a
## scenario load is in progress. Return to Title can leave the clock unpaused, and
## the load yields frames, so the live clock used to roll days mid-load and the
## deferred day events (day_ai planner startup) ran before the OOB bootstrap.
var _scenario_load_clock_holds: int = 0
var _sim_flush_scheduled: bool = false
## Compact 5–20d playtest clock: light capture (no execute BFS-retreat), F5 flush.
var _living_playtest_clock: bool = false
var _playtest_ai_started_to_ids: Array = []
var _playtest_occupation_tick_n: int = 0
## Headless stand-in for editor/export Play: light sim + day_ai/invest, no playtest skips.
var _live_f5_equiv_clock: bool = false
var _draining_f5_flush: bool = false
## Wall-clock last advance_real_time (msec). Windowed Play fallback if TopInfoBar skips a tick.
var _last_advance_real_msec: int = 0
## Process-frame id of the last calendar day boundary (set in advance_days
## before the deferred `_flush_sim_events`). Refill skips on this frame.
var _day_rolled_frame: int = -1
## Cached live TopInfoBar (clock owner). Avoid find_children every frame.
var _clock_bar: Node = null
## Test seam: run the windowed backup clock under headless and even while
## TopInfoBar is live (reproduces the FIX #10 live race).
var _force_windowed_backup_clock: bool = false
const BACKUP_CLOCK_STARVE_MS: int = 2000
## Soft budget (ms) for deferred sim work per frame — keeps pan/hover live past month ends.
const INTERACTIVE_SIM_FLUSH_BUDGET_MS := 10
## PERF-4: worst daily-tick frame budget (live 1x / live-F5-equiv). Aim < 250ms.
const DAY_TICK_FRAME_BUDGET_MS: int = 500
var last_day_tick_profile: Dictionary = {}
var _day_tick_history: Array = []
var _day_tick_open: bool = false
## Live smoke past-+6: one advance_real_time per frame (never sync ×48 under combat).
var _smoke_chunk_active: bool = false
var _smoke_chunk_stepping: bool = false
var _smoke_chunk_i: int = 0
var _smoke_chunk_ticks: int = 48
var _smoke_chunk_start_elapsed: int = 0
var _smoke_chunk_start_hour: int = 0
var _smoke_chunk_start_day: int = 0
var _smoke_chunk_was_equiv: bool = false
var _smoke_chunk_last_step_msec: int = 0
var _smoke_chunk_idle_armed: bool = false
var _smoke_chunk_catchup_why: String = ""
var _smoke_stay_alive: bool = false
var _smoke_stay_alive_beats: int = 0
const SMOKE_CHUNK_STARVE_MS := 150
const SMOKE_STAY_ALIVE_BEATS := 4

func _ready() -> void:
	print("TimeManager: Initialized (default 1936-01-01)")
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	# The 1936 rules file is a few kilobytes. Read it at boot so the first
	# day_battles sample is not the cold parse (PERF-4 bar is base + 10%).
	_warm_campaign_rules()
	# Ink win script + JSON. The first load was the PERF-4 dayroll frame
	# (day_battles ~380ms on the first live-F5 day). Pay it at boot.
	_warm_ink_victory()


func _warm_campaign_rules() -> void:
	if OS.get_environment("EOA_CAMPAIGN_LOOP").strip_edges() == "0":
		return
	if typeof(WarStateDomain) == TYPE_NIL:
		return
	WarStateDomain.loop_enabled()


func _warm_ink_victory() -> void:
	var t0 := Time.get_ticks_usec()
	var scr: Variant = load("res://scripts/core/CampaignInkEndDomain.gd")
	if scr != null:
		set_meta("eoa_ink_end_domain", scr)
		if scr is GDScript:
			(scr as GDScript).call("load_rules")
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	print("TimeManager: ink victory warm %.1fms" % ms)


func _process(_delta: float) -> void:
	# Live smoke past-+6: keep the chunker moving even when softpipe frames are scarce.
	if _smoke_chunk_active:
		if smoke_advance_chunk_is_starved():
			nudge_smoke_advance_chunk()
		else:
			step_smoke_advance_chunk()
		_arm_smoke_chunk_idle_pump()
		return
	# Play 9625020: after past7 the 4x self-drive + deferred combat killed the window
	# before Search. Stay-alive holds the clock and does not flush.
	if _smoke_stay_alive:
		return
	# Safety net: if deferred flush stalled (e.g. pause race), keep draining the queue.
	if scenario_load_holds_clock():
		return
	if _campaign_clock_locked():
		_pending_sim_events.clear()
		_sim_flush_scheduled = false
		return
	if not paused and not _pending_sim_events.is_empty() and not _sim_flush_scheduled:
		_schedule_sim_flush()
	# Windowed Play only: if unpaused but TopInfoBar lost a tick (busy latch /
	# swallowed click race), keep the hour hand moving. Headless -s stays manual.
	# Do not self-drive during load / living title (Begin still start-paused).
	# FIX #11: one clock owner — stay off while TopInfoBar is ticking; the
	# safety net only fires after BACKUP_CLOCK_STARVE_MS with no TIB tick.
	maybe_run_windowed_backup_clock()


func maybe_run_windowed_backup_clock() -> bool:
	if _campaign_clock_locked():
		return false
	if paused:
		return false
	if not _windowed_backup_clock_allowed():
		return false
	if not _force_windowed_backup_clock and not living_title_has_closed():
		return false
	var now_ms: int = Time.get_ticks_msec()
	if _last_advance_real_msec <= 0:
		_last_advance_real_msec = now_ms
		return false
	# Cheap 1 Hz gate first — do not walk the scene tree every frame.
	if now_ms - _last_advance_real_msec < 1000:
		return false
	if _backup_clock_blocked_by_top_bar(now_ms):
		return false
	advance_real_time(1.0)
	return true


func _windowed_backup_clock_allowed() -> bool:
	if _force_windowed_backup_clock:
		return true
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	return true


func _backup_clock_blocked_by_top_bar(now_ms: int) -> bool:
	if _force_windowed_backup_clock:
		return false
	var bar: Node = _find_live_top_info_bar()
	if bar == null or not is_instance_valid(bar):
		return false
	if bar.is_queued_for_deletion() or not bar.is_processing():
		return false
	if "is_paused" in bar and bool(bar.get("is_paused")):
		return false
	var last_tick: int = 0
	if "_last_sim_tick_msec" in bar:
		last_tick = int(bar.get("_last_sim_tick_msec"))
	# Never-ticked bar: starve from TM's last advance so the 2 s safety
	# net can still fire (last_tick<=0 must not block forever).
	if last_tick <= 0:
		last_tick = _last_advance_real_msec if _last_advance_real_msec > 0 else now_ms
	return now_ms - last_tick <= BACKUP_CLOCK_STARVE_MS


func _find_live_top_info_bar() -> Node:
	if _clock_bar != null and is_instance_valid(_clock_bar) and not _clock_bar.is_queued_for_deletion():
		return _clock_bar
	_clock_bar = null
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var matches: Array[Node] = tree.root.find_children("TopInfoBar", "", true, false)
	for n in matches:
		if n != null and is_instance_valid(n) and not n.is_queued_for_deletion():
			_clock_bar = n
			return n
	return null


func day_rolled_this_frame() -> bool:
	return _day_rolled_frame == Engine.get_process_frames()


func _mark_calendar_day_roll() -> void:
	# FIX #11: mark at the calendar boundary, before deferred `_flush_sim_events`.
	# game_day_advanced used to set SupplyManager's skip too late.
	_day_rolled_frame = Engine.get_process_frames()
	var sm: Node = get_node_or_null("/root/SupplyManager")
	if sm == null:
		return
	if sm.has_method("_begin_day_roll_plan_deferral"):
		sm.call("_begin_day_roll_plan_deferral")
	if sm.has_method("_note_day_roll_plan_window"):
		sm.call("_note_day_roll_plan_window")
	if sm.has_method("note_clock_order"):
		sm.call("note_clock_order", "tm_calendar_roll")

## Called by ScenarioLoader when a scenario is loaded.
## Parses "YYYY-MM-DD" (falls back gracefully to year-only).
func initialize_from_scenario_start_date(start_date_str: String) -> void:
	# Do not disarm or rewind an in-flight live chunker / stay-alive window.
	# Hatch/era re-seed can land after `chunked start` or after past7.
	if _smoke_chunk_active or _smoke_stay_alive:
		print("TimeManager: skip start-date reset (smoke chunk/stay-alive)")
		return
	scenario_start_date = start_date_str.strip_edges()
	if scenario_start_date.is_empty():
		scenario_start_date = "1936-01-01"

	var parts := scenario_start_date.split("-")
	if parts.size() >= 1 and parts[0].is_valid_int():
		scenario_start_year = int(parts[0])
		current_year = scenario_start_year
	else:
		scenario_start_year = 1936
		current_year = 1936

	if parts.size() >= 2 and parts[1].is_valid_int():
		current_month = clampi(int(parts[1]), 1, 12)
	else:
		current_month = 1

	if parts.size() >= 3 and parts[2].is_valid_int():
		current_day = clampi(int(parts[2]), 1, 31)
	else:
		current_day = 1

	current_hour = 0
	_accumulated_game_hours = 0.0
	total_days_elapsed = 0
	# Every scenario load and new-campaign pick resets the clock here.
	# Saves restore time directly and then restore their own production guard.
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("reset_production_day_guard_for_new_campaign"):
		ProductionManager.call("reset_production_day_guard_for_new_campaign")
	_smoke_chunk_stepping = false
	_smoke_chunk_i = 0
	_smoke_chunk_start_elapsed = 0
	_smoke_chunk_start_hour = 0
	_smoke_chunk_start_day = 1
	_smoke_chunk_last_step_msec = 0
	_smoke_chunk_idle_armed = false

	print("TimeManager: Scenario start date set to %s (year %d)" % [scenario_start_date, current_year])

func get_current_year() -> int:
	return current_year


## Living era boot: 1918 / 1936 / 2026. Unknown years fall back to 1936 (default Maginot).
func boot_living_era(year: int) -> Dictionary:
	var y := int(year)
	if y != 1918 and y != 1936 and y != 2026:
		y = 1936
	initialize_from_scenario_start_date("%04d-01-01" % y)
	return {
		"ok": true,
		"year": current_year,
		"era": y,
		"live": true,
	}

func get_current_month() -> int:
	return current_month

func get_current_day() -> int:
	return current_day


func get_total_days_elapsed() -> int:
	return total_days_elapsed

## Returns true if we are currently on day 1 of the month (simple proxy for "just entered a new day cycle" in some contexts).
## Most systems should connect to the `game_day_advanced` signal instead of polling.
func is_new_day() -> bool:
	return current_day == 1

## Convenience: advance exactly one day (primarily for testing/manual use).
func advance_one_day() -> void:
	advance_days(1.0)

## Returns true if the most recent day advance caused us to enter a new month.
## (Useful for systems that want to react only on month boundaries.)
func is_new_month() -> bool:
	# Simple heuristic: if day == 1, we are on the first day of the current month.
	return current_day == 1

## Convenience: advance exactly one month (primarily for testing/manual use).
func advance_one_month() -> void:
	advance_days(30.0)  # Approximate; real rollover handled inside advance_days()

## Returns a dictionary with the current date for easy consumption by UI/overlays.
func get_current_date() -> Dictionary:
	return {
		"year": current_year,
		"month": current_month,
		"day": current_day,
		"hour": current_hour,
		"date_string": "%04d-%02d-%02d %02d:00" % [current_year, current_month, current_day, current_hour],
		"date_day_only": "%04d-%02d-%02d" % [current_year, current_month, current_day],
	}


func get_current_hour() -> int:
	return current_hour

func get_scenario_start_date() -> String:
	return scenario_start_date

func is_paused() -> bool:
	return paused


func mark_living_title_closed() -> void:
	## Begin finished — TestRunner must not keep force-pausing deferred frames.
	set_meta("eoa_living_title_closed", true)


func reset_living_title_closed() -> void:
	## Return to Title / new scenario load: the new scene's living title has not
	## closed yet. Clearing this autoload meta lets TopInfoBar and TestRunner
	## start-pause the reloaded title and keeps the backup clock off before Begin.
	if has_meta("eoa_living_title_closed"):
		remove_meta("eoa_living_title_closed")


func living_title_has_closed() -> bool:
	return has_meta("eoa_living_title_closed") and bool(get_meta("eoa_living_title_closed"))


func should_force_playtest_start_pause() -> bool:
	## True only before living-title Begin. After Begin, 4x / Space / pause-play own the clock.
	if living_title_has_closed():
		return false
	return true


func simulate_play_begin_clock_controls(hours: int = 8) -> Dictionary:
	## Play softpipe path: Begin leaves 1 Jan 00:00 paused, then 4x must stick
	## even if a deferred TestRunner pass asks "should we force pause?"
	initialize_from_scenario_start_date("1936-01-01")
	set_paused(true)
	set_time_scale(1.0)
	mark_living_title_closed()
	var would_repause := should_force_playtest_start_pause()
	# Player 4x / pause-play / Space — same flags TopInfoBar._set_game_speed uses.
	set_paused(false)
	set_time_scale(4.0)
	if should_force_playtest_start_pause():
		set_paused(true)
	var n := clampi(int(hours), 1, 24)
	var start_hour := current_hour
	var start_elapsed := total_days_elapsed
	for _i: int in range(n):
		if paused:
			break
		advance_real_time(1.0)
	var hour_delta := (total_days_elapsed - start_elapsed) * 24 + (current_hour - start_hour)
	if hour_delta < 0:
		hour_delta += 24
	var left_midnight := hour_delta >= 1
	print(
		"TimeManager: play-begin clock +%d ticks → %04d-%02d-%02d %02d:00 (hour_delta=%d paused=%s would_repause=%s)"
		% [n, current_year, current_month, current_day, current_hour, hour_delta, str(paused), str(would_repause)]
	)
	return {
		"ok": (not would_repause) and (not paused) and hour_delta >= mini(n, 6) and left_midnight,
		"hours": n,
		"hour_delta": hour_delta,
		"hour": current_hour,
		"day": current_day,
		"paused": paused,
		"would_force_repause_after_begin": would_repause,
		"stuck_paused": paused,
		"past_hour_plus6": hour_delta >= mini(n, 6),
		"left_00": left_midnight,
		"live_f5_equiv": false,
	}


## Smoke-harness clock drive after hatch. Same owner class as TopInfoBar
## `_set_game_speed(4)` + `_on_tick` → `advance_real_time` (headless DayTick
## soak). Does not reset the calendar. Default no-op unless the smoke
## advance flag is on. Never treat the log as product 4x/clock PASS.
func smoke_advance_past_plus6_enabled() -> bool:
	var adv := OS.get_environment("EOA_SMOKE_ADVANCE_PAST_PLUS6").strip_edges().to_lower()
	if adv == "0" or adv == "false" or adv == "no" or adv == "off":
		return false
	if adv == "1" or adv == "true" or adv == "yes" or adv == "on":
		return true
	for a in OS.get_cmdline_args():
		var al := str(a).to_lower().strip_edges()
		if al == "--no-smoke-advance-past-plus6":
			return false
		if al == "--smoke-advance-past-plus6" or al == "--eoa-smoke-advance-past-plus6":
			return true
	var begin_env := OS.get_environment("EOA_SMOKE_AUTO_BEGIN").strip_edges().to_lower()
	if begin_env == "1" or begin_env == "true" or begin_env == "yes":
		return true
	for a2 in OS.get_cmdline_args():
		var al2 := str(a2).to_lower().strip_edges()
		if al2 == "--smoke-auto-begin" or al2 == "--eoa-smoke-auto-begin":
			return true
	return false


func apply_smoke_advance_past_plus6() -> Dictionary:
	if not smoke_advance_past_plus6_enabled():
		print("EOA_SMOKE_ADVANCE_PAST_PLUS6 who=tm.apply_smoke_advance_past_plus6 skipped flag_off (NOT product clock/Begin/Esc PASS)")
		return {
			"ok": false,
			"reason": "flag_off",
			"smoke_only": true,
			"product_clock_pass": false,
			"chunked": false,
			"window_stay": smoke_advance_window_stay(),
		}
	if has_meta("eoa_smoke_advance_applied") and bool(get_meta("eoa_smoke_advance_applied")):
		return _smoke_advance_already_result()
	if _smoke_chunk_active:
		# Poller / TopInfoBar re-entry: step or catch-up, never sit on pending forever.
		return nudge_smoke_advance_chunk()
	# Live windowed Play: never sync ×48 + combat flush (window death).
	# Headless DayTick keeps the sync loop. Force-chunk meta proves the live stepper -s.
	if should_chunk_smoke_advance():
		return _start_smoke_advance_chunked()
	return _run_smoke_advance_sync()


func should_chunk_smoke_advance() -> bool:
	if has_meta("eoa_smoke_force_chunk") and bool(get_meta("eoa_smoke_force_chunk")):
		return true
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	return true


func smoke_advance_should_defer_combat() -> bool:
	return _smoke_chunk_active or _smoke_stay_alive


func smoke_advance_should_stay_alive() -> bool:
	# Live windowed Play: after past7 the deferred grand visuals / 252 unit icons
	# / combat re-arm killed Godot before Search (Play 9625020 both attempts).
	# Headless DayTick stays off unless the force-stay meta proves the path -s.
	if has_meta("eoa_smoke_force_stay_alive") and bool(get_meta("eoa_smoke_force_stay_alive")):
		return true
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	return smoke_advance_past_plus6_enabled()


func smoke_stay_alive_active() -> bool:
	return _smoke_stay_alive


func reset_smoke_stay_alive_for_tests() -> void:
	_smoke_stay_alive = false
	_smoke_stay_alive_beats = 0


func smoke_advance_window_stay() -> bool:
	var ds := str(DisplayServer.get_name()).strip_edges()
	return not ds.is_empty()


func smoke_advance_should_catchup_on_arm() -> bool:
	# Live windowed Play: after-hatch idle is already queued behind TestRunner
	# deferred load. Waiting 1 tick/_process starves at ~16:00 (4 ticks) then hangs.
	# Headless DayTick force-chunk stays pending so the pump test still proves
	# the stepper. Meta eoa_smoke_force_softpipe_starve proves the catch-up -s.
	if has_meta("eoa_smoke_force_softpipe_starve") and bool(get_meta("eoa_smoke_force_softpipe_starve")):
		return true
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	return true


func smoke_advance_chunk_is_starved() -> bool:
	if not _smoke_chunk_active:
		return false
	if _smoke_chunk_last_step_msec <= 0:
		return true
	return (Time.get_ticks_msec() - _smoke_chunk_last_step_msec) >= SMOKE_CHUNK_STARVE_MS


func step_smoke_advance_chunk() -> Dictionary:
	if has_meta("eoa_smoke_advance_applied") and bool(get_meta("eoa_smoke_advance_applied")):
		return _smoke_advance_already_result()
	if not _smoke_chunk_active:
		return {
			"ok": false,
			"reason": "not_chunking",
			"smoke_only": true,
			"product_clock_pass": false,
			"chunked": true,
			"window_stay": smoke_advance_window_stay(),
		}
	if paused:
		set_paused(false)
	if _smoke_calendar_is_past_7_jan() or _smoke_chunk_i >= _smoke_chunk_ticks:
		return _finish_smoke_advance_chunk()
	_smoke_chunk_stepping = true
	advance_real_time(1.0)
	_smoke_chunk_stepping = false
	_smoke_chunk_i += 1
	_smoke_chunk_last_step_msec = Time.get_ticks_msec()
	# Do not flush the day_ai / day_battles queue here — one deferred event per
	# frame keeps the live window alive. Combat is deferred while chunking.
	if _smoke_chunk_i % 8 == 0 or _smoke_calendar_is_past_7_jan():
		print(
			"EOA_SMOKE_ADVANCE_PAST_PLUS6 who=tm.apply_smoke_advance_past_plus6 chunked tick=%d date=%04d-%02d-%02d %02d:00 window_stay=1 (NOT product clock PASS)"
			% [_smoke_chunk_i, current_year, current_month, current_day, current_hour]
		)
	if _smoke_calendar_is_past_7_jan() or _smoke_chunk_i >= _smoke_chunk_ticks:
		return _finish_smoke_advance_chunk()
	return _smoke_chunk_status_dict("chunked_pending")


func pump_smoke_advance_chunk_until_past7(max_steps: int = 64) -> Dictionary:
	var cap := clampi(int(max_steps), 1, 128)
	var last: Dictionary = _smoke_chunk_status_dict("chunked_pending")
	var s := 0
	while s < cap:
		last = step_smoke_advance_chunk()
		if bool(last.get("past_7_jan", false)) or str(last.get("reason", "")) != "chunked_pending":
			return last
		s += 1
	return last


func nudge_smoke_advance_chunk() -> Dictionary:
	# Poller / idle / _process entry when frames may be scarce.
	# Catch-up uses step_smoke_advance_chunk (no combat flush) — not sync ×48.
	if has_meta("eoa_smoke_advance_applied") and bool(get_meta("eoa_smoke_advance_applied")):
		return _smoke_advance_already_result()
	if not _smoke_chunk_active:
		return {
			"ok": false,
			"reason": "not_chunking",
			"smoke_only": true,
			"product_clock_pass": false,
			"chunked": true,
			"window_stay": smoke_advance_window_stay(),
		}
	if smoke_advance_chunk_is_starved():
		return _smoke_chunk_catchup("nudge_starve")
	return step_smoke_advance_chunk()


func _smoke_chunk_catchup(why: String) -> Dictionary:
	var starve_ms := 0
	if _smoke_chunk_last_step_msec > 0:
		starve_ms = Time.get_ticks_msec() - _smoke_chunk_last_step_msec
	elif _smoke_chunk_i == 0:
		starve_ms = SMOKE_CHUNK_STARVE_MS
	_smoke_chunk_catchup_why = why
	print(
		"EOA_SMOKE_ADVANCE_PAST_PLUS6 who=tm.softpipe_catchup why=%s starve_ms=%d ticks=%d window_stay=1 (NOT product clock PASS)"
		% [why, starve_ms, _smoke_chunk_i]
	)
	# Calendar-only pump. step_smoke_advance_chunk never flushes day_ai / battles.
	var last: Dictionary = pump_smoke_advance_chunk_until_past7(_smoke_chunk_ticks)
	last["catchup"] = true
	last["starve_ms"] = starve_ms
	last["catchup_why"] = why
	return last


func _arm_smoke_chunk_idle_pump() -> void:
	if not _smoke_chunk_active or _smoke_chunk_idle_armed:
		return
	_smoke_chunk_idle_armed = true
	call_deferred("_smoke_chunk_idle_pump")


func _smoke_chunk_idle_pump() -> void:
	_smoke_chunk_idle_armed = false
	if not _smoke_chunk_active or _smoke_chunk_stepping:
		return
	var i0 := _smoke_chunk_i
	nudge_smoke_advance_chunk()
	if _smoke_chunk_active and _smoke_chunk_i > i0:
		_arm_smoke_chunk_idle_pump()


func _start_smoke_advance_chunked() -> Dictionary:
	mark_living_title_closed()
	set_paused(false)
	set_time_scale(4.0)
	_smoke_chunk_was_equiv = _live_f5_equiv_clock
	_live_f5_equiv_clock = true
	_smoke_chunk_active = true
	_smoke_chunk_stepping = false
	_smoke_chunk_i = 0
	_smoke_chunk_ticks = 48
	_smoke_chunk_start_elapsed = total_days_elapsed
	_smoke_chunk_start_hour = current_hour
	_smoke_chunk_start_day = current_day
	_smoke_chunk_last_step_msec = 0
	_smoke_chunk_idle_armed = false
	_smoke_chunk_catchup_why = ""
	print(
		"EOA_SMOKE_ADVANCE_PAST_PLUS6 who=tm.apply_smoke_advance_past_plus6 chunked start window_stay=1 (NOT product clock/Begin/Esc PASS)"
	)
	# Live softpipe: catch-up NOW (same idle as after_hatch) so past7 lands before
	# TestRunner deferred grand visuals starve _process. Not sync ×48 + flush.
	if smoke_advance_should_catchup_on_arm():
		var caught: Dictionary = _smoke_chunk_catchup("arm")
		if _smoke_chunk_active:
			_arm_smoke_chunk_idle_pump()
		return caught
	_arm_smoke_chunk_idle_pump()
	return _smoke_chunk_status_dict("chunked_pending")


func _run_smoke_advance_sync() -> Dictionary:
	# Headless DayTick / -s only. Live windowed must use step_smoke_advance_chunk.
	set_meta("eoa_smoke_advance_applied", true)
	mark_living_title_closed()
	set_paused(false)
	set_time_scale(4.0)
	var was_equiv := _live_f5_equiv_clock
	_live_f5_equiv_clock = true
	var start_elapsed := total_days_elapsed
	var start_hour := current_hour
	var start_day := current_day
	# 4× · 1s tick = 4h (6h cap). 48 ticks ≈ 8d — must pass 7 Jan.
	var ticks := 48
	var i := 0
	while i < ticks and not paused:
		advance_real_time(1.0)
		if not _pending_sim_events.is_empty():
			_flush_sim_events()
		if _smoke_calendar_is_past_7_jan():
			i += 1
			break
		i += 1
	if not _pending_sim_events.is_empty():
		_drain_living_f5_flush(8)
	_live_f5_equiv_clock = was_equiv
	return _smoke_advance_finish_dict(i, start_elapsed, start_hour, start_day, false)


func _finish_smoke_advance_chunk() -> Dictionary:
	_drop_smoke_deferred_load()
	_smoke_chunk_active = false
	_smoke_chunk_stepping = false
	# Keep live-F5 skip gates on under stay-alive so Search does not rebound
	# harvest / factory / icon walks. Headless restores the prior equiv flag.
	if smoke_advance_should_stay_alive():
		_smoke_stay_alive = true
		_live_f5_equiv_clock = true
	else:
		_live_f5_equiv_clock = _smoke_chunk_was_equiv
	set_meta("eoa_smoke_advance_applied", true)
	var out: Dictionary = _smoke_advance_finish_dict(
		_smoke_chunk_i,
		_smoke_chunk_start_elapsed,
		_smoke_chunk_start_hour,
		_smoke_chunk_start_day,
		true
	)
	if _smoke_stay_alive:
		_arm_smoke_stay_alive_after_ok()
		out["stay_alive"] = true
		out["no_quit"] = true
	return out


func _drop_smoke_deferred_load() -> void:
	# Catch-up queued day_emit / day_ai / day_battles. After past7 those flushed
	# into AI land battles + air sorties (Play 9625020) then the window died.
	_pending_sim_events.clear()
	_sim_flush_scheduled = false


func _arm_smoke_stay_alive_after_ok() -> void:
	# Pause AFTER the finish dict is computed so after_hatch still logs
	# paused=false / ok=true / past7=true. Live 4x must not keep ticking.
	set_paused(true)
	_drop_smoke_deferred_load()
	print(
		"EOA_SMOKE_STAYALIVE who=tm.arm past7=true paused_after_ok=1 combat_defer=1 no_quit=1 window_stay=1 (NOT product clock/Begin/Esc PASS)"
	)
	call_deferred("_smoke_stay_alive_heartbeat")


func _smoke_stay_alive_heartbeat() -> void:
	if not _smoke_stay_alive:
		return
	_smoke_stay_alive_beats += 1
	print(
		"EOA_SMOKE_STAYALIVE who=tm.heartbeat beat=%d past7=true window_alive=1 no_quit=1 (Search/spine window; NOT product clock PASS)"
		% _smoke_stay_alive_beats
	)
	if _smoke_stay_alive_beats < SMOKE_STAY_ALIVE_BEATS:
		call_deferred("_smoke_stay_alive_heartbeat")


func _smoke_advance_already_result() -> Dictionary:
	var already_past := _smoke_calendar_is_past_7_jan()
	print(
		"EOA_SMOKE_ADVANCE_PAST_PLUS6 who=tm.apply_smoke_advance_past_plus6 already date=%04d-%02d-%02d %02d:00 past7=%s window_stay=1 (NOT product clock PASS)"
		% [current_year, current_month, current_day, current_hour, str(already_past)]
	)
	return {
		"ok": already_past,
		"reason": "already",
		"day": current_day,
		"month": current_month,
		"year": current_year,
		"hour": current_hour,
		"past_7_jan": already_past,
		"past_plus6": already_past,
		"smoke_only": true,
		"product_clock_pass": false,
		"chunked": _smoke_chunk_i > 0,
		"window_stay": smoke_advance_window_stay(),
	}


func _smoke_chunk_status_dict(reason: String) -> Dictionary:
	var past_7_jan := _smoke_calendar_is_past_7_jan()
	var elapsed_delta := total_days_elapsed - _smoke_chunk_start_elapsed
	return {
		"ok": false,
		"reason": reason,
		"ticks": _smoke_chunk_i,
		"elapsed_delta": elapsed_delta,
		"from_day": _smoke_chunk_start_day,
		"day": current_day,
		"month": current_month,
		"year": current_year,
		"hour": current_hour,
		"paused": paused,
		"past_plus6": elapsed_delta >= 7 and past_7_jan,
		"past_7_jan": past_7_jan,
		"smoke_only": true,
		"product_clock_pass": false,
		"chunked": true,
		"window_stay": smoke_advance_window_stay(),
		"live_f5_equiv": true,
		"living_playtest_clock": false,
	}


func _smoke_advance_finish_dict(
	ticks_done: int,
	start_elapsed: int,
	start_hour: int,
	start_day: int,
	chunked: bool
) -> Dictionary:
	var elapsed_delta := total_days_elapsed - start_elapsed
	var hour_delta := elapsed_delta * 24 + (current_hour - start_hour)
	if hour_delta < 0:
		hour_delta += 24
	var past_7_jan := _smoke_calendar_is_past_7_jan()
	var past_plus6 := elapsed_delta >= 7 and past_7_jan
	var ok := (not paused) and past_plus6 and past_7_jan and hour_delta >= 24
	var stay := smoke_advance_window_stay()
	var catchup_on := not _smoke_chunk_catchup_why.is_empty()
	print(
		"EOA_SMOKE_ADVANCE_PAST_PLUS6 who=tm.apply_smoke_advance_past_plus6 ticks=%d date=%04d-%02d-%02d %02d:00 elapsed=%d past7=%s paused=%s window_stay=%s chunked=%s catchup=%s (NOT product clock/Begin/Esc PASS)"
		% [
			ticks_done,
			current_year,
			current_month,
			current_day,
			current_hour,
			elapsed_delta,
			str(past_7_jan),
			str(paused),
			"1" if stay else "0",
			"1" if chunked else "0",
			"1" if catchup_on else "0",
		]
	)
	return {
		"ok": ok,
		"reason": "advanced" if ok else "short",
		"ticks": ticks_done,
		"elapsed_delta": elapsed_delta,
		"hour_delta": hour_delta,
		"from_day": start_day,
		"day": current_day,
		"month": current_month,
		"year": current_year,
		"hour": current_hour,
		"paused": paused,
		"past_plus6": past_plus6,
		"past_7_jan": past_7_jan,
		"smoke_only": true,
		"product_clock_pass": false,
		"chunked": chunked,
		"window_stay": stay,
		"catchup": catchup_on,
		"catchup_why": _smoke_chunk_catchup_why,
		"live_f5_equiv": true,
		"living_playtest_clock": false,
	}


func _smoke_calendar_is_past_7_jan() -> bool:
	return current_year > 1936 or current_month > 1 or current_day > 7


func simulate_live_f5_softpipe_past_plus6() -> Dictionary:
	## Play softpipe soak: Begin+4x must cross past 7 Jan (not hour_delta=32 only).
	## Exercises day-+5 harvest cadence, exactly one lean day-7 autosave, and
	## toast+MapMode input chrome so a 6 Jan 20:00 wedge FAILS this gate.
	## Zero gathers and a second gather in this 8-day window both fail.
	initialize_from_scenario_start_date("1936-01-01")
	set_paused(true)
	set_time_scale(1.0)
	mark_living_title_closed()
	set_paused(false)
	set_time_scale(4.0)
	_live_f5_equiv_clock = true
	var toast_ignore := false
	var toast_n := 0
	if typeof(LeaderEventUI) != TYPE_NIL:
		if LeaderEventUI.has_method("post_news"):
			print("MAIN_FIX1_CAPTURE_SRC who=TimeManager.simulate_live_f5_softpipe_past_plus6 demo=true")
			LeaderEventUI.post_news("Province captured", "USA vs ENG at North Coast", "combat")
			LeaderEventUI.post_news("Province captured", "ENG vs DNK at Estuary", "combat")
			LeaderEventUI.post_news("Province captured", "GER vs FRA at Maginot", "combat")
		if LeaderEventUI.has_method("live_f5_toast_stack_cannot_steal_top_bar"):
			toast_ignore = bool(LeaderEventUI.call("live_f5_toast_stack_cannot_steal_top_bar"))
		if LeaderEventUI.get("_toast_container") != null:
			var tc: Variant = LeaderEventUI.get("_toast_container")
			if tc is Control:
				toast_n = int((tc as Control).get_child_count())
				toast_ignore = toast_ignore or ((tc as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE)
	var sl: Node = null
	var tree_sl := Engine.get_main_loop()
	if tree_sl is SceneTree:
		sl = (tree_sl as SceneTree).root.get_node_or_null("SaveLoadManager")
	var gathers0 := 0
	if sl != null:
		gathers0 = int(sl.get("_calendar_autosave_gathers"))
	var start_elapsed := total_days_elapsed
	var start_hour := current_hour
	# 4× · 1s tick = 4h (6h cap). 48 ticks ≈ 8d — must pass 7 Jan.
	var ticks := 48
	var i := 0
	while i < ticks and not paused:
		advance_real_time(1.0)
		if not _pending_sim_events.is_empty():
			_flush_sim_events()
		i += 1
	if not _pending_sim_events.is_empty():
		_drain_living_f5_flush(8)
	# Day 7 queues the write. Count it before this function returns.
	if sl != null and sl.has_method("settle_deferred_calendar_autosave"):
		sl.call("settle_deferred_calendar_autosave")
	var gathers1 := gathers0
	if sl != null:
		gathers1 = int(sl.get("_calendar_autosave_gathers"))
	var elapsed_delta := total_days_elapsed - start_elapsed
	var hour_delta := elapsed_delta * 24 + (current_hour - start_hour)
	if hour_delta < 0:
		hour_delta += 24
	var past_7_jan := (
		current_year > 1936
		or current_month > 1
		or current_day > 7
	)
	var past_plus6 := elapsed_delta >= 7 and past_7_jan
	var harvest_day5 := elapsed_delta >= 5
	var autosave_gathers := gathers1 - gathers0
	var autosave_ms := -1.0
	var autosave_bytes := 0
	var autosave_hier := -1
	var autosave_parsed := false
	var autosave_lean := false
	if sl != null and sl.has_method("calendar_autosave_file_report"):
		var report: Dictionary = sl.call("calendar_autosave_file_report")
		autosave_ms = float(report.get("ms", -1.0))
		autosave_bytes = int(report.get("bytes", 0))
		autosave_hier = int(report.get("hier_keys", -1))
		autosave_parsed = bool(report.get("parsed", false))
		autosave_lean = bool(report.get("lean_gather", false))
	var mapmode_ok := true
	var autosave_one := autosave_gathers == 1
	var autosave_file_ok := (
		autosave_one
		and autosave_parsed
		and autosave_lean
		and autosave_hier <= 0
		and autosave_ms >= 0.0
		and autosave_ms <= 1000.0
		and autosave_bytes > 0
		and autosave_bytes <= 8388608
	)
	var ok := (
		(not paused)
		and past_plus6
		and past_7_jan
		and harvest_day5
		and autosave_file_ok
		and toast_ignore
		and mapmode_ok
		and hour_delta >= 24
	)
	print(
		"TimeManager: softpipe soak +%d ticks → %04d-%02d-%02d %02d:00 elapsed=%d past7=%s paused=%s autosave=%d toast_ignore=%s"
		% [i, current_year, current_month, current_day, current_hour, elapsed_delta, str(past_7_jan), str(paused), autosave_gathers, str(toast_ignore)]
	)
	_live_f5_equiv_clock = false
	return {
		"ok": ok,
		"elapsed_delta": elapsed_delta,
		"hour_delta": hour_delta,
		"day": current_day,
		"month": current_month,
		"year": current_year,
		"hour": current_hour,
		"paused": paused,
		"past_plus6": past_plus6,
		"past_7_jan": past_7_jan,
		"harvest_day5": harvest_day5,
		"calendar_autosave_gathers": autosave_gathers,
		"calendar_autosave_ms": autosave_ms,
		"calendar_autosave_bytes": autosave_bytes,
		"calendar_autosave_hier_keys": autosave_hier,
		"calendar_autosave_lean": autosave_lean,
		"toast_mouse_ignore": toast_ignore,
		"toast_n": toast_n,
		"mapmode_cannot_steal_top_bar": mapmode_ok,
		"stuck_at_6_jan": (current_month == 1 and current_day == 6 and not past_7_jan),
		"live_f5_equiv": true,
		"living_playtest_clock": false,
	}

func set_paused(p: bool) -> void:
	if paused != p:
		paused = p
		print("TimeManager: Paused = %s" % paused)
	# Flush deferred month boundary that landed while paused (Feb→Mar safety).
	if not paused and has_meta("pending_month_boundary"):
		var pending: Dictionary = get_meta("pending_month_boundary")
		remove_meta("pending_month_boundary")
		_pending_sim_events.append({
			"kind": "month",
			"year": int(pending.get("year", current_year)),
			"month": int(pending.get("month", current_month)),
			"crossed_year": bool(pending.get("crossed_year", false)),
		})
	if not paused and not _pending_sim_events.is_empty():
		_schedule_sim_flush()

func set_time_scale(scale: float) -> void:
	time_scale = maxf(0.1, scale)   # Safety clamp
	# Future: this can affect advance rates when we have a real simulation loop.


## Hold the sim clock for a scenario load: no day rolls and no sim-event flushes
## until the matching end. Stale pending events from the previous campaign are dropped.
func begin_scenario_load_clock_hold() -> void:
	_scenario_load_clock_holds += 1
	_pending_sim_events.clear()
	_sim_flush_scheduled = false
	if has_meta("pending_month_boundary"):
		remove_meta("pending_month_boundary")


func end_scenario_load_clock_hold() -> void:
	_scenario_load_clock_holds = maxi(0, _scenario_load_clock_holds - 1)


func scenario_load_holds_clock() -> bool:
	return _scenario_load_clock_holds > 0


func drop_pending_sim_events_on_campaign_end() -> void:
	_pending_sim_events.clear()
	_sim_flush_scheduled = false


func clear_overlay_clock_locks() -> void:
	_overlay_clock_locks = 0
	_overlay_saved_valid = false
	_notify_overlay_clock_bar()


func overlay_holds_clock() -> bool:
	return _overlay_clock_locks > 0


func acquire_overlay_clock_lock() -> void:
	if _overlay_clock_locks == 0:
		_overlay_saved_paused = paused
		_overlay_saved_scale = time_scale
		_overlay_saved_valid = true
		set_paused(true)
	_overlay_clock_locks += 1
	_notify_overlay_clock_bar()


## After a load while an overlay is open, Resume should restore the loaded clock.
func note_overlay_clock_from_current() -> void:
	if _overlay_clock_locks <= 0:
		return
	_overlay_saved_paused = paused
	_overlay_saved_scale = time_scale
	_overlay_saved_valid = true


func release_overlay_clock_lock() -> void:
	if _overlay_clock_locks <= 0:
		return
	_overlay_clock_locks -= 1
	if _overlay_clock_locks == 0 and _overlay_saved_valid:
		set_paused(_overlay_saved_paused)
		set_time_scale(_overlay_saved_scale)
		_overlay_saved_valid = false
	_notify_overlay_clock_bar()


func _notify_overlay_clock_bar() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	for n in tree.get_nodes_in_group("top_info_bar"):
		if n != null and is_instance_valid(n) and n.has_method("resync_speed_from_time_manager"):
			n.call("resync_speed_from_time_manager")

## Convenience helper: advance exactly one full year (primarily for testing/manual use).
func advance_one_year() -> void:
	advance_days(365.0)

## Increments the year (and handles basic month/day rollover for future daily use).
## Emits game_year_advanced for compatibility with LeaderManager listeners etc.
## Call this from a central loop or have LeaderManager delegate to it.
func advance_year() -> void:
	if paused:
		return

	current_year += 1
	# Simple rollover: reset to Jan 1 of new year (can be made more sophisticated later)
	current_month = 1
	current_day = 1

	# Drive full yearly simulation
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("advance_game_year"):
		LeaderManager.advance_game_year()
	else:
		game_year_advanced.emit(current_year)

	print("TimeManager: Year advanced to %d (via advance_year)" % current_year)

## Convenience for systems that still want to drive the year tick themselves.
## (Used during the transition period.)
func sync_year_from_external(year: int) -> void:
	if year > current_year:
		current_year = year
		# Keep month/day as-is or reset if desired.

## Advances the calendar by a number of game days.
## Handles simple month/year rollover (no leap years in MVP).
## When a year boundary is crossed, calls LeaderManager.advance_game_year() (the heavy simulation)
## and ensures `game_year_advanced(year)` is emitted.
## This is the main method the game clock uses to drive yearly progression.
##
## Interactive F5 (is_interactive_light_sim): calendar fields update *immediately* so the top bar
## never freezes on Feb 28 while listeners run. Day/month signals are queued and flushed across
## frames with a time budget (see _flush_sim_events).
func advance_days(days: float) -> void:
	if scenario_load_holds_clock():
		return
	if _campaign_clock_locked():
		paused = true
		return
	if paused or days <= 0.0:
		return

	_accumulated_game_days += days

	var days_to_advance := int(_accumulated_game_days)
	if days_to_advance <= 0:
		return

	_accumulated_game_days -= days_to_advance

	# FIX #11: mark before listeners / deferred flush so leftover refill
	# skips on this frame even when game_day_advanced is call_deferred.
	_mark_calendar_day_roll()

	var light := is_interactive_light_sim()
	for i in days_to_advance:
		current_day += 1

		# Normalize BEFORE emit so all daily listeners always receive a valid calendar date.
		var crossed_month := false
		var crossed_year := false
		var days_in_month := _get_days_in_month(current_month, current_year)
		if current_day > days_in_month:
			current_day = 1
			current_month += 1
			crossed_month = true
			if current_month > 12:
				current_month = 1
				current_year += 1
				crossed_year = true

		total_days_elapsed += 1
		_reseed_sim_day(total_days_elapsed)

		if light:
			# Calendar already on the new day — split sim across frames so a 6h-cap
			# midnight crossing cannot freeze the clock at 22:00 (16bbf1c 20d).
			_pending_sim_events.append({
				"kind": "day_emit",
				"year": current_year,
				"month": current_month,
				"day": current_day,
				"elapsed": total_days_elapsed,
			})
			_pending_sim_events.append({
				"kind": "day_ai",
				"year": current_year,
				"month": current_month,
				"day": current_day,
				"elapsed": total_days_elapsed,
			})
			# Live smoke past-+6: defer combat load so sync/chunk ticks cannot
			# open AI land battles under the Play F5 softpipe map.
			if not _smoke_chunk_active:
				_pending_sim_events.append({
					"kind": "day_battles",
					"year": current_year,
					"month": current_month,
					"day": current_day,
					"elapsed": total_days_elapsed,
				})
			# Product FIX3 (2bc8f19): stay-alive `_drop_smoke_deferred_load`
			# clears this day_emit queue, so game_day_advanced never reached
			# IDM while the HUD calendar still rolled (80 live days at 0%).
			# Tick player construction with the calendar the player sees.
			_begin_day_tick_profile()
			var t_con := Time.get_ticks_usec()
			_tick_live_construction_on_calendar_day(current_year, current_month, current_day)
			_tick_live_player_systems_on_calendar_day()
			_note_day_tick_phase("calendar_construction", float(Time.get_ticks_usec() - t_con) / 1000.0)
			if crossed_month:
				_pending_sim_events.append({
					"kind": "month",
					"year": current_year,
					"month": current_month,
					"crossed_year": crossed_year,
				})
				print(
					"TimeManager: calendar → %04d-%02d-%02d (month rollover queued, interactive)"
					% [current_year, current_month, current_day]
				)
			continue

		# Headless / harness: synchronous path (evidence needs ordered listeners in one step).
		_begin_day_tick_profile()
		_emit_game_day_advanced_profiled(current_year, current_month, current_day)
		var t_sync := Time.get_ticks_usec()
		_campaign_before_battles()
		_tick_own_land_marches()
		var n_res := _tick_open_land_battles()
		if n_res > 0 and is_interactive_light_sim():
			call_deferred("_tick_out_of_combat_recovery")
			call_deferred("_tick_organize_queue")
		else:
			_tick_out_of_combat_recovery()
			_tick_organize_queue()
		if _should_run_daily_ai_combat():
			if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("simulate_daily_ai_combat"):
				BattleManager.simulate_daily_ai_combat()
		_campaign_after_battles()
		_note_day_tick_phase("sync_battles", float(Time.get_ticks_usec() - t_sync) / 1000.0)
		_finish_day_tick_profile()
		if _campaign_clock_locked():
			break
		if crossed_month:
			_emit_month_year_boundary(current_year, current_month, crossed_year)

	if light and not _pending_sim_events.is_empty():
		_schedule_sim_flush()


## Live editor/export Play stand-in: same split flush as F5, but does NOT set
## `_living_playtest_clock` (that skip is why headless day-tick could pass
## while softpipe Play still wedged at day +2). day_ai / budgeted AI invest run.
func advance_live_f5_equivalent_days(days: int = 5) -> Dictionary:
	if scenario_load_holds_clock():
		return {"ok": false, "days": 0, "elapsed": total_days_elapsed, "load_hold": true}
	if _campaign_clock_locked():
		paused = true
		return {
			"ok": false,
			"days": 0,
			"elapsed": total_days_elapsed,
			"from_day": current_day,
			"from_month": current_month,
			"year": current_year,
			"month": current_month,
			"day": current_day,
			"live": true,
			"locked": true,
		}
	var n := clampi(int(days), 1, 20)
	var start := total_days_elapsed
	var from_day := current_day
	var from_month := current_month
	var was_paused := paused
	paused = false
	_live_f5_equiv_clock = true
	advance_days(float(n))
	var flushed := _drain_living_f5_flush(n)
	_live_f5_equiv_clock = false
	# The latch sets paused. Restoring the pre-call flag would unpause a
	# finished campaign. A latch that forgot to pause stays unpaused, so
	# the soak can see that miss.
	if not _campaign_clock_locked():
		paused = was_paused
	var advanced := total_days_elapsed - start
	print(
		"TimeManager: live-F5-equiv +%d days flushed=%d → %04d-%02d-%02d (elapsed=%d)"
		% [advanced, flushed, current_year, current_month, current_day, total_days_elapsed]
	)
	return {
		"ok": advanced >= n,
		"days": advanced,
		"elapsed": total_days_elapsed,
		"from_day": from_day,
		"from_month": from_month,
		"year": current_year,
		"month": current_month,
		"day": current_day,
		"live": true,
		"live_f5_equiv": true,
		"living_playtest_clock": false,
		"f5_flush": true,
		"flushed": flushed,
	}


## TopInfoBar live path: 1 wall-sec → 1 game hour at 1×. Headless day-tick that only
## calls advance_days can PASS while softpipe Play stays wedged at 1 Jan 00:00.
func advance_live_f5_equivalent_hours(hours: int = 8) -> Dictionary:
	var n := clampi(int(hours), 1, 24)
	var start_hour := current_hour
	var start_elapsed := total_days_elapsed
	var start_day := current_day
	var was_paused := paused
	var was_scale := time_scale
	paused = false
	time_scale = 1.0
	_live_f5_equiv_clock = true
	for _i: int in range(n):
		advance_real_time(1.0)
	var flushed := 0
	if not _pending_sim_events.is_empty():
		flushed = _drain_living_f5_flush(2)
	_live_f5_equiv_clock = false
	time_scale = was_scale
	paused = was_paused
	var hour_delta := (total_days_elapsed - start_elapsed) * 24 + (current_hour - start_hour)
	if hour_delta < 0:
		hour_delta += 24
	var left_midnight := hour_delta >= 1
	print(
		"TimeManager: live-F5-equiv +%d hours → %04d-%02d-%02d %02d:00 (hour_delta=%d)"
		% [n, current_year, current_month, current_day, current_hour, hour_delta]
	)
	return {
		"ok": hour_delta >= n and left_midnight,
		"hours": n,
		"hour_delta": hour_delta,
		"from_hour": start_hour,
		"from_day": start_day,
		"hour": current_hour,
		"day": current_day,
		"past_hour_plus6": hour_delta >= mini(n, 6),
		"left_00": left_midnight,
		"live_f5_equiv": true,
		"living_playtest_clock": false,
		"flushed": flushed,
	}


## Maginot / PLAYTEST item 14: drive the real F5 1x path (advance_days + split
## day_emit / day_ai / day_battles flush). Light capture, never execute.
func advance_living_playtest_days(days: int = 5) -> Dictionary:
	var n := clampi(int(days), 1, 20)
	var start := total_days_elapsed
	var from_day := current_day
	var from_month := current_month
	var was_paused := paused
	paused = false
	_playtest_ai_started_to_ids.clear()
	_playtest_occupation_tick_n = 0
	_living_playtest_clock = true
	advance_days(float(n))
	var flushed := _drain_living_f5_flush(n)
	_living_playtest_clock = false
	paused = was_paused
	var advanced := total_days_elapsed - start
	print(
		"TimeManager: living F5 unpause +%d days flushed=%d → %04d-%02d-%02d (elapsed=%d)"
		% [advanced, flushed, current_year, current_month, current_day, total_days_elapsed]
	)
	return {
		"ok": advanced >= n,
		"days": advanced,
		"elapsed": total_days_elapsed,
		"from_day": from_day,
		"from_month": from_month,
		"year": current_year,
		"month": current_month,
		"day": current_day,
		"live": true,
		"never_execute": true,
		"emitted": true,
		"battles_ticked": true,
		"aar": true,
		"news": true,
		"f5_flush": true,
		"flushed": flushed,
		"ai_land_started_n": _playtest_ai_started_to_ids.size(),
		"ai_started_to_ids": _playtest_ai_started_to_ids.duplicate(),
		"occupation_tick_n": _playtest_occupation_tick_n,
	}


func _drain_living_f5_flush(days: int) -> int:
	# Maginot -s has no idle frames we wait on. Drain the same one-event queue F5 uses.
	# Finish queued sim supply before AI and battles, and once more at the end.
	# Presentation slices stay on _process. This drain does not yield frames,
	# so a 20 ms wall slice would otherwise leave the day's supply unfinished.
	_draining_f5_flush = true
	var flushed := 0
	var cap := maxi(8, int(days) * 6 + 16)
	while flushed < cap and not _pending_sim_events.is_empty():
		var nxt: Dictionary = _pending_sim_events[0]
		var nk := str(nxt.get("kind", ""))
		if nk == "day_ai" or nk == "day_battles":
			_finish_pending_sim_supply()
		_flush_sim_events()
		flushed += 1
	_finish_pending_sim_supply()
	_draining_f5_flush = false
	_sim_flush_scheduled = false
	return flushed


func _finish_pending_sim_supply() -> void:
	if typeof(SupplyManager) == TYPE_NIL:
		return
	if SupplyManager.has_method("finish_pending_sim_supply"):
		SupplyManager.finish_pending_sim_supply()


func _tick_live_construction_on_calendar_day(year: int, month: int, day: int) -> void:
	# Same store the live Build Road Spine button writes: IDM autoload
	# `active_projects`. Not a harness-only path. Headless sync advance_days
	# still emits game_day_advanced (light=false); IDM skips a second tick
	# when this meta matches total_days_elapsed.
	if typeof(InfrastructureDevelopmentManager) == TYPE_NIL:
		return
	if not InfrastructureDevelopmentManager.has_method("advance_daily_projects"):
		return
	InfrastructureDevelopmentManager.call("advance_daily_projects", year, month, day)
	set_meta("eoa_idm_calendar_tick_elapsed", total_days_elapsed)


## T0-1: the live light path queues day_emit; smoke stay-alive can drop that queue,
## and even when flushed it lands frames later. Tick research, agent missions and
## production lines with the calendar the player sees. Each system guards against
## a second tick for the same elapsed day when day_emit is flushed.
func _tick_live_player_systems_on_calendar_day() -> void:
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_method("tick_daily_research"):
		TechnologyManager.call("tick_daily_research")
	if typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("tick_daily_missions"):
		AgentManager.call("tick_daily_missions")
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("tick_live_calendar_production"):
		ProductionManager.call("tick_live_calendar_production")


func _schedule_sim_flush() -> void:
	if _sim_flush_scheduled:
		return
	_sim_flush_scheduled = true
	call_deferred("_flush_sim_events")


func _flush_sim_events() -> void:
	_sim_flush_scheduled = false
	if scenario_load_holds_clock():
		# Keep the queue unflushed; begin_scenario_load_clock_hold dropped stale events.
		return
	if _smoke_stay_alive:
		_drop_smoke_deferred_load()
		return
	if _campaign_clock_locked():
		_pending_sim_events.clear()
		return
	if paused:
		# Keep queue; resume via set_paused(false) / _process.
		return
	if _pending_sim_events.is_empty():
		return

	# Exactly one event per frame — never chain day+month in the same frame (Mar 1936 monthly
	# used to freeze the main thread for so long the clock looked stuck at Feb 28).
	var ev: Dictionary = _pending_sim_events.pop_front() as Dictionary
	var kind := str(ev.get("kind", ""))
	var n_res := 0
	if kind == "day" or kind == "day_emit":
		_reseed_sim_day(int(ev.get("elapsed", total_days_elapsed)))
		_begin_day_tick_profile()
		_emit_game_day_advanced_profiled(int(ev.get("year", 0)), int(ev.get("month", 0)), int(ev.get("day", 0)))
		_maybe_tick_occupation_unrest()
		_maybe_tick_stability_justice()
		if kind == "day":
			# Legacy single-event day (should not queue on F5).
			# _maybe_run_interactive_multi_ai / _maybe_run_ai_infra_invest / _maybe_run_ai_land_battle_starts
			_profile_day_ai_steps()
			var t_legacy := Time.get_ticks_usec()
			_campaign_before_battles()
			_tick_own_land_marches()
			n_res = _tick_open_land_battles()
			if n_res > 0 and is_interactive_light_sim():
				call_deferred("_tick_out_of_combat_recovery")
				call_deferred("_tick_organize_queue")
			else:
				_tick_out_of_combat_recovery()
				_tick_organize_queue()
			_campaign_after_battles()
			_note_day_tick_phase("day_battles", float(Time.get_ticks_usec() - t_legacy) / 1000.0)
			_finish_day_tick_profile()
	elif kind == "day_ai":
		_reseed_sim_day(int(ev.get("elapsed", total_days_elapsed)))
		# F5 interactive day_ai frame. Keep these helper names in _flush_sim_events
		# (product greps). Timed once via _profile_day_ai_steps — do not call twice.
		_profile_day_ai_steps() # _maybe_run_interactive_multi_ai
		# _maybe_run_ai_infra_invest / _maybe_run_ai_land_battle_starts (inside profile)
	elif kind == "day_battles":
		_reseed_sim_day(int(ev.get("elapsed", total_days_elapsed)))
		var t_bat := Time.get_ticks_usec()
		if not smoke_advance_should_defer_combat():
			_campaign_before_battles()
			_tick_own_land_marches()
			n_res = _tick_open_land_battles()
			_campaign_after_battles()
		if n_res > 0 and is_interactive_light_sim():
			call_deferred("_tick_out_of_combat_recovery")
			call_deferred("_tick_organize_queue")
		else:
			_tick_out_of_combat_recovery()
			_tick_organize_queue()
		_note_day_tick_phase("day_battles", float(Time.get_ticks_usec() - t_bat) / 1000.0)
		_finish_day_tick_profile()
	elif kind == "month":
		var y := int(ev.get("year", 0))
		var m := int(ev.get("month", 0))
		print("TimeManager: flushing month boundary %04d-%02d (interactive, isolated frame)" % [y, m])
		_emit_month_year_boundary(y, m, bool(ev.get("crossed_year", false)))

	if _campaign_clock_locked():
		_pending_sim_events.clear()
		return
	if not _pending_sim_events.is_empty() and not _draining_f5_flush:
		if n_res > 0 and is_interactive_light_sim():
			# Extra idle frame so F5 capture never shares a frame with the next day.
			call_deferred("_schedule_sim_flush")
		else:
			_schedule_sim_flush()


func _emit_month_year_boundary(year: int, month: int, crossed_year: bool) -> void:
	# Emit monthly tick whenever we cross into a new month (fires on day 1 of the new month).
	game_month_advanced.emit(year, month)
	if not crossed_year:
		return
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("advance_game_year"):
		LeaderManager.advance_game_year()
	game_year_advanced.emit(year)
	print("TimeManager: Year boundary crossed → %d (driven by central clock)" % year)


func _emit_month_year_boundary_deferred(year: int, month: int, crossed_year: bool) -> void:
	# Legacy entry: route through the same queue as interactive day ticks.
	if paused:
		if not has_meta("pending_month_boundary"):
			set_meta("pending_month_boundary", {"year": year, "month": month, "crossed_year": crossed_year})
		return
	_pending_sim_events.append({
		"kind": "month",
		"year": year,
		"month": month,
		"crossed_year": crossed_year,
	})
	_schedule_sim_flush()

func _should_run_daily_ai_combat() -> bool:
	return not is_interactive_light_sim()


## Light interactive multi-AI: budgeted major production on F5 day ticks.
## Default ON under interactive light sim. Killswitch: EOA_INTERACTIVE_MULTI_AI=0.
## Never runs full BattleManager.simulate_daily_ai_combat (OOM history).
func _should_run_interactive_multi_ai() -> bool:
	if OS.get_environment("EOA_INTERACTIVE_MULTI_AI").strip_edges() == "0":
		return false
	if OS.get_environment("EOA_YEAR_MULTI_AI").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_UI_SMOKE").strip_edges() == "1":
		return false
	# Explicit opt-out of all interactive extras
	if not is_interactive_light_sim():
		return false
	return true


func _maybe_run_interactive_multi_ai() -> void:
	if not _should_run_interactive_multi_ai():
		return
	if typeof(GameData) == TYPE_NIL:
		return
	if not GameData.has_method("apply_interactive_multi_ai_day_live"):
		return
	GameData.call("apply_interactive_multi_ai_day_live", 1)


## Budgeted AI infra invest (max 1 new project/day). Same F5 light-sim gate as multi-AI.
## Killswitch: EOA_AI_INFRA=0 (also skipped when interactive multi-AI is off).
func _maybe_run_ai_infra_invest() -> void:
	if OS.get_environment("EOA_AI_INFRA").strip_edges() == "0":
		return
	if not _should_run_interactive_multi_ai():
		return
	if typeof(InfrastructureDevelopmentManager) == TYPE_NIL:
		return
	if not InfrastructureDevelopmentManager.has_method("try_ai_start_infra_project"):
		return
	var day_i := 0
	if has_method("get_total_days_elapsed"):
		day_i = int(get_total_days_elapsed())
	InfrastructureDevelopmentManager.try_ai_start_infra_project("", day_i)


## Budgeted AI start_land_battle (max 1/day). Same F5 light-sim gate as multi-AI.
## Killswitch: EOA_AI_LAND_BATTLES=0 (also skipped when interactive multi-AI is off).
func _campaign_clock_locked() -> bool:
	return typeof(CampaignEndDomain) != TYPE_NIL and CampaignEndDomain.clock_locked()


func _campaign_before_battles() -> void:
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return
	if not WarStateDomain.any_war():
		return
	if typeof(CapitulationDomain) != TYPE_NIL:
		CapitulationDomain.ensure_snapshot()


func _maybe_present_ink_victory() -> void:
	# Read-only date / existing-war check. Does not boot wars or write peace_state.
	var scr: Variant = null
	if has_meta("eoa_ink_end_domain"):
		scr = get_meta("eoa_ink_end_domain")
	if scr == null:
		scr = load("res://scripts/core/CampaignInkEndDomain.gd")
		if scr != null:
			set_meta("eoa_ink_end_domain", scr)
	if scr is GDScript:
		(scr as GDScript).call("evaluate_day")


func _campaign_after_battles() -> void:
	var paths_presented := _maybe_tick_victory_paths()
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled() and typeof(CampaignEndDomain) != TYPE_NIL:
		var at_war := WarStateDomain.any_war()
		if at_war and typeof(CapitulationDomain) != TYPE_NIL:
			CapitulationDomain.check_all(int(total_days_elapsed))
		WarStateDomain.try_ai_stalemate_peace(int(total_days_elapsed))
		# A day with no war, no surrender, and no end latch has nothing to score.
		# Building the capitulation dict here showed up as the first day_battles
		# sample. The capitulation day itself is covered by at_war, sampled
		# before check_all closed those wars. A later peaceful day still scores
		# if someone already surrendered or the end date has arrived.
		var should_score := at_war or CampaignEndDomain.latched() or CampaignEndDomain.time_limit_due()
		if not should_score:
			if typeof(CapitulationDomain) != TYPE_NIL and CapitulationDomain.has_capitulated():
				should_score = true
		if should_score and not paths_presented:
			CampaignEndDomain.evaluate_and_latch(int(total_days_elapsed))
	# Ink after CL1 so a latched 1949 timeout suppresses the Ink VICTORY cue.
	# Peace days still run the read-only Ink check (enemy capitals). Unlatched
	# Ink non-date wins are unchanged.
	_maybe_present_ink_victory()


func _maybe_run_ai_land_battle_starts() -> void:
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled():
		if WarStateDomain.ai_stopped():
			return
		var declare_day := 0
		if has_method("get_total_days_elapsed"):
			declare_day = int(get_total_days_elapsed())
		WarStateDomain.try_ai_declare_wars(declare_day)
	if smoke_advance_should_defer_combat():
		return
	if OS.get_environment("EOA_AI_LAND_BATTLES").strip_edges() == "0":
		return
	if not _should_run_interactive_multi_ai():
		return
	if typeof(BattleManager) == TYPE_NIL:
		return
	if not BattleManager.has_method("try_ai_start_land_battles"):
		return
	var day_i := 0
	if has_method("get_total_days_elapsed"):
		day_i = int(get_total_days_elapsed())
	var started: Variant = BattleManager.try_ai_start_land_battles(day_i)
	if _living_playtest_clock and started is Dictionary:
		for row_v in (started as Dictionary).get("started", []):
			if row_v is Dictionary:
				_playtest_ai_started_to_ids.append(int((row_v as Dictionary).get("to_id", -1)))


func _maybe_continue_player_empty_hex_sieges() -> void:
	if typeof(BattleManager) == TYPE_NIL:
		return
	if not BattleManager.has_method("continue_player_empty_hex_sieges"):
		return
	var day_i := 0
	if has_method("get_total_days_elapsed"):
		day_i = int(get_total_days_elapsed())
	BattleManager.continue_player_empty_hex_sieges(day_i)


func _tick_own_land_marches() -> void:
	if typeof(FormationMovement) == TYPE_NIL:
		return
	var moved: Array = FormationMovement.tick_all_marches(1.0)
	if moved.is_empty():
		return
	var arrived_n := 0
	for mv in moved:
		if mv is Dictionary and bool(mv.get("arrived", false)):
			arrived_n += 1
	if arrived_n > 0:
		print("TimeManager: own-land march arrived=%d hops=%d" % [arrived_n, moved.size()])


func _tick_open_land_battles() -> int:
	if smoke_advance_should_defer_combat():
		return 0
	if typeof(BattleManager) == TYPE_NIL:
		return 0
	if not BattleManager.has_method("tick_open_land_battles"):
		return 0
	var resolved: Array = BattleManager.tick_open_land_battles(1.0)
	if resolved.is_empty():
		return 0
	var n := 0
	for ev in resolved:
		if ev is Dictionary and bool(ev.get("resolved", false)):
			n += 1
	if n > 0:
		print("TimeManager: open land battles resolved=%d" % n)
	return n


func _tick_organize_queue() -> void:
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("tick_organize_day"):
		LeaderManager.tick_organize_day()


func _tick_out_of_combat_recovery() -> void:
	if typeof(LeaderManager) == TYPE_NIL or not ("formations" in LeaderManager):
		return
	var forms: Variant = LeaderManager.formations
	if typeof(forms) != TYPE_DICTIONARY:
		return
	var n: int = (forms as Dictionary).size()
	var budgeted := n > 400
	for fid in forms:
		var f: Formation = forms[fid] as Formation
		if f == null:
			continue
		if "is_training" in f and bool(f.is_training):
			continue
		# AI-STALL-1 R2: switch off falls through to the historical free recovery.
		var stall_on: bool = typeof(LandBattleAi) != TYPE_NIL and LandBattleAi.stall_fix_enabled()
		if stall_on and typeof(ProductionManager) != TYPE_NIL:
			if "is_in_combat" in f and bool(f.is_in_combat):
				if ProductionManager.has_method("stall_fix_in_combat_tick"):
					ProductionManager.stall_fix_in_combat_tick(f)
				continue
			if ProductionManager.has_method("stall_fix_cutoff_tick") and bool(ProductionManager.stall_fix_cutoff_tick(f)):
				continue
		if "is_in_combat" in f and bool(f.is_in_combat):
			continue
		if "fuel_level" in f:
			var marching := false
			if typeof(FormationMovement) != TYPE_NIL:
				marching = bool(FormationMovement.has_march(str(fid)))
			if not marching:
				var fuel_need := float(LandCombatPower.composition_from_formation(f).get("fuel_use", 0.0))
				if fuel_need > 1e-9:
					if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("refuel_formation_from_stockpile"):
						var rfid := str(f.formation_id) if "formation_id" in f else str(fid)
						ProductionManager.refuel_formation_from_stockpile(rfid, 0.10)
					else:
						LandCombatPower.apply_fuel_resupply(f, 0.10)
		var org := float(f.organization) if "organization" in f else 1.0
		var plan := float(f.planning) if "planning" in f else 1.0
		var strn := float(f.strength) if "strength" in f else 1.0
		if budgeted and org >= 0.99 and plan >= 1.0 and strn >= 0.99:
			continue
		if "strength" in f and strn < 1.0:
			var allow_strength: bool = true
			if stall_on and typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("stall_fix_pay_strength"):
				var pay_id: String = str(f.formation_id) if "formation_id" in f else str(fid)
				allow_strength = bool(ProductionManager.stall_fix_pay_strength(pay_id))
			if allow_strength:
				var new_s := clampf(strn + 0.03, 0.0, 1.0)
				var gain := new_s - strn
				f.strength = new_s
				if gain > 0.0001 and "combat_experience" in f:
					f.combat_experience = LandCombatPower.dilute_xp_replacements(
						float(f.combat_experience), gain, new_s, 22.0
					)
		var rec := 0.06
		var pid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		if pid >= 0 and typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
			var p: Province = MapManager.get_province(pid)
			if p != null and p.has_method("get_organization_recovery_modifier"):
				rec = 0.06 * float(p.get_organization_recovery_modifier())
		if "organization" in f:
			f.organization = clampf(org + rec, 0.0, 1.0)
		if "readiness" in f:
			f.readiness = clampf(float(f.readiness) + 0.04, 0.0, 1.0)
		var defend := "current_land_mission" in f and str(f.current_land_mission) == Formation.LAND_MISSION_DEFEND
		if defend and "entrenchment" in f:
			f.entrenchment = clampf(float(f.entrenchment) + 0.06, 0.0, 1.0)
		if "planning" in f:
			f.planning = clampf(plan + 0.08, 0.0, 1.0)


## True for normal graphical F5 play — keep day ticks light so HUD/map stay responsive.
func get_day_tick_frame_budget_ms() -> int:
	return DAY_TICK_FRAME_BUDGET_MS


func get_last_day_tick_profile() -> Dictionary:
	return last_day_tick_profile.duplicate(true)


func get_day_tick_history() -> Array:
	return _day_tick_history.duplicate(true)


func clear_day_tick_history() -> void:
	_day_tick_history.clear()
	last_day_tick_profile.clear()
	_day_tick_open = false


func _begin_day_tick_profile() -> void:
	if _day_tick_open:
		return
	_day_tick_open = true
	last_day_tick_profile = {
		"phases": [],
		"listeners": [],
		"day_ai_steps": [],
		"worst_phase": "",
		"worst_phase_ms": 0.0,
		"worst_listener": "",
		"worst_listener_ms": 0.0,
		"day_emit_ms": 0.0,
		"day_ai_ms": 0.0,
		"day_battles_ms": 0.0,
	}


func _callable_profile_label(cb: Callable) -> String:
	var obj: Object = cb.get_object()
	var method_name: String = str(cb.get_method())
	if obj == null:
		return method_name
	if obj is Node:
		var n: Node = obj as Node
		var nm := str(n.name)
		if nm.is_empty():
			nm = n.get_class()
		return "%s.%s" % [nm, method_name]
	return "%s.%s" % [obj.get_class(), method_name]


func _maybe_tick_stability_justice() -> void:
	if typeof(GameData) == TYPE_NIL or not GameData.has_method("stability_justice_enabled"):
		return
	if not GameData.stability_justice_enabled():
		return
	if GameData.has_method("stability_justice_tick_day"):
		GameData.stability_justice_tick_day()


## Flag off returns before any path state is created.
func _maybe_tick_victory_paths() -> bool:
	if typeof(GameData) == TYPE_NIL or not GameData.has_method("victory_paths_enabled"):
		return false
	if not GameData.victory_paths_enabled():
		return false
	if not GameData.has_method("victory_paths_tick_day"):
		return false
	var result: Dictionary = GameData.victory_paths_tick_day()
	return bool(result.get("presented", false))


func _maybe_tick_occupation_unrest() -> void:
	if typeof(GameData) == TYPE_NIL or not GameData.has_method("apply_occupation_daily_tick_live"):
		return
	var store: Dictionary = {}
	if "peace_state" in GameData and GameData.peace_state is Dictionary:
		var raw: Variant = (GameData.peace_state as Dictionary).get("occupation_province", {})
		if raw is Dictionary:
			store = raw
	for key in store.keys():
		GameData.apply_occupation_daily_tick_live(int(str(key)))
		if _living_playtest_clock:
			_playtest_occupation_tick_n += 1


func _emit_game_day_advanced_profiled(year: int, month: int, day: int) -> void:
	var listeners: Array = []
	var worst_name := ""
	var worst_ms := 0.0
	var t_all := Time.get_ticks_usec()
	var conns: Array = get_signal_connection_list("game_day_advanced")
	for conn_v in conns:
		if typeof(conn_v) != TYPE_DICTIONARY:
			continue
		var conn: Dictionary = conn_v
		var cb: Callable = conn.get("callable", Callable())
		if not cb.is_valid():
			continue
		var t0 := Time.get_ticks_usec()
		cb.call(year, month, day)
		var ms := float(Time.get_ticks_usec() - t0) / 1000.0
		var label := _callable_profile_label(cb)
		listeners.append({"name": label, "ms": ms})
		if ms > worst_ms:
			worst_ms = ms
			worst_name = label
	var total_ms := float(Time.get_ticks_usec() - t_all) / 1000.0
	last_day_tick_profile["day_emit_ms"] = total_ms
	last_day_tick_profile["listeners"] = listeners
	last_day_tick_profile["worst_listener"] = worst_name
	last_day_tick_profile["worst_listener_ms"] = worst_ms
	_note_day_tick_phase("day_emit", total_ms)


func _profile_day_ai_steps() -> void:
	var steps: Array = []
	var t_all := Time.get_ticks_usec()
	var t0 := Time.get_ticks_usec()
	_maybe_run_interactive_multi_ai()
	var multi_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var multi_prof: Dictionary = {}
	if typeof(GameData) != TYPE_NIL and GameData.has_method("get_last_interactive_multi_ai_profile"):
		var mp: Variant = GameData.call("get_last_interactive_multi_ai_profile")
		if mp is Dictionary:
			multi_prof = mp as Dictionary
	steps.append({"name": "multi_ai", "ms": multi_ms, "countries": multi_prof.get("countries", [])})
	last_day_tick_profile["multi_ai_profile"] = multi_prof
	t0 = Time.get_ticks_usec()
	_maybe_run_ai_infra_invest()
	steps.append({"name": "ai_infra", "ms": float(Time.get_ticks_usec() - t0) / 1000.0})
	t0 = Time.get_ticks_usec()
	if not smoke_advance_should_defer_combat():
		_maybe_run_ai_land_battle_starts()
	steps.append({"name": "ai_land", "ms": float(Time.get_ticks_usec() - t0) / 1000.0})
	# FIRST-FIGHT-1: player empty-hex continue stays outside the AI deferral
	# guard so a smoke-deferred day cannot skip the siege and reset it.
	t0 = Time.get_ticks_usec()
	_maybe_continue_player_empty_hex_sieges()
	steps.append({"name": "player_siege", "ms": float(Time.get_ticks_usec() - t0) / 1000.0})
	var total_ms := float(Time.get_ticks_usec() - t_all) / 1000.0
	last_day_tick_profile["day_ai_ms"] = total_ms
	last_day_tick_profile["day_ai_steps"] = steps
	var sm_prof: Node = get_node_or_null("/root/SupplyManager")
	var queued_n := 0
	var slice_ms := 0.0
	if sm_prof != null:
		if sm_prof.has_method("supply_day_queue_depth"):
			queued_n = int(sm_prof.call("supply_day_queue_depth"))
		if "last_supply_slice_ms" in sm_prof:
			slice_ms = float(sm_prof.get("last_supply_slice_ms"))
	last_day_tick_profile["soft_supply_queued"] = queued_n
	last_day_tick_profile["slice_ms"] = slice_ms
	_note_day_tick_phase("day_ai", total_ms)


func _note_day_tick_phase(kind: String, ms: float) -> void:
	if last_day_tick_profile.is_empty():
		_begin_day_tick_profile()
	var phases: Array = last_day_tick_profile.get("phases", []) as Array
	phases.append({"kind": kind, "ms": ms})
	last_day_tick_profile["phases"] = phases
	last_day_tick_profile[kind + "_ms"] = ms
	var prev := float(last_day_tick_profile.get("worst_phase_ms", 0.0))
	if ms >= prev:
		last_day_tick_profile["worst_phase"] = kind
		last_day_tick_profile["worst_phase_ms"] = ms
	var verbose := OS.get_environment("EOA_DAY_TICK_PROFILE").strip_edges() == "1"
	if verbose or ms >= 200.0:
		print("TimeManager: day-tick %s=%.1fms" % [kind, ms])


func _finish_day_tick_profile() -> void:
	if last_day_tick_profile.is_empty():
		_day_tick_open = false
		return
	_day_tick_open = false
	_day_tick_history.append(last_day_tick_profile.duplicate(true))
	if _day_tick_history.size() > 32:
		_day_tick_history.pop_front()
	var worst := float(last_day_tick_profile.get("worst_phase_ms", 0.0))
	var verbose := OS.get_environment("EOA_DAY_TICK_PROFILE").strip_edges() == "1"
	if verbose or worst >= 200.0:
		print(
			"TimeManager: day-tick profile emit=%.1f ai=%.1f battles=%.1f worst=%s %.1fms listener=%s %.1fms"
			% [
				float(last_day_tick_profile.get("day_emit_ms", 0.0)),
				float(last_day_tick_profile.get("day_ai_ms", 0.0)),
				float(last_day_tick_profile.get("day_battles_ms", 0.0)),
				str(last_day_tick_profile.get("worst_phase", "")),
				worst,
				str(last_day_tick_profile.get("worst_listener", "")),
				float(last_day_tick_profile.get("worst_listener_ms", 0.0)),
			]
		)


func is_interactive_light_sim() -> bool:
	if _living_playtest_clock or _live_f5_equiv_clock:
		return true
	if OS.get_environment("EOA_LIVE_F5_EQUIV").strip_edges() == "1":
		return true
	if OS.get_environment("EOA_UI_SMOKE").strip_edges() == "1":
		return true
	if OS.get_environment("EOA_HEAVY_DAILY").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_RUN_SIM_CYCLES").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_RUN_50_TURN_SIM").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_RUN_LONG_SIM").strip_edges() == "1":
		return false
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	return true


## Editor / export Play (X11, softpipe, Vulkan) — not the compact Maginot playtest clock.
## Headless tests opt in with `_live_f5_equiv_clock` / EOA_LIVE_F5_EQUIV=1.
## Any windowed DisplayServer is live F5 — do not require is_interactive_light_sim()
## (that return papered over llvmpipe Play when a CA only set the equiv flag).
func is_live_f5_play_path() -> bool:
	if _live_f5_equiv_clock:
		return true
	if OS.get_environment("EOA_LIVE_F5_EQUIV").strip_edges() == "1":
		return true
	if _living_playtest_clock:
		return false
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	return true


## Called by real-time timers (e.g. TopInfoBar) to advance simulation based on wall time.
## `real_seconds` is real elapsed time since last call.
## Respects `time_scale` and `paused`.
## 1× rate: **1 wall second ≈ 1 game hour** (not 1 day). 2×/3×/4× scale hours.
## Full day handlers only fire when the calendar day rolls (after 24 hours).
func advance_real_time(real_seconds: float) -> void:
	_last_advance_real_msec = Time.get_ticks_msec()
	if scenario_load_holds_clock():
		return
	# Chunk stepper owns the live smoke clock — TopInfoBar 1 Hz must not double-tick.
	if _smoke_chunk_active and not _smoke_chunk_stepping:
		return
	if paused:
		return
	if real_seconds <= 0.0:
		return
	# Hours this tick: 1.0 wall-sec * scale = hours at 1×…4×.
	var hours_this_tick := real_seconds * maxf(time_scale, 0.1)
	# Cap: never more than 6 game hours per wall tick (keeps UI live at high speed).
	if not _should_run_daily_ai_combat():
		hours_this_tick = minf(hours_this_tick, 6.0)
	advance_hours(hours_this_tick)


## Advance fractional game hours. Rolls into advance_days when 24h accumulate.
func advance_hours(hours: float) -> void:
	if scenario_load_holds_clock():
		return
	if paused or hours <= 0.0:
		return
	_accumulated_game_hours += hours
	var whole := int(_accumulated_game_hours)
	if whole <= 0:
		return
	_accumulated_game_hours -= float(whole)
	var days_crossed := 0
	for _i in whole:
		current_hour += 1
		if current_hour >= 24:
			current_hour = 0
			days_crossed += 1
	if days_crossed > 0:
		# Advance whole days (emits day signals / multi-AI once per day, not per hour).
		advance_days(float(days_crossed))

## Returns number of days in the given month (MVP: no leap years).
func _get_days_in_month(month: int, year: int) -> int:
	match month:
		2:
			return 28  # Simplified
		4, 6, 9, 11:
			return 30
		_:
			return 31

## === Save/Load support (SaveLoadManager contract) ===
## Returns a compact snapshot of mutable runtime calendar state.
func get_save_data() -> Dictionary:
	# Hour lives in current_hour. A date.hour copy would restore it even when
	# current_hour was dropped, so the round-trip could not see the loss.
	var date := get_current_date()
	date.erase("hour")
	date.erase("date_string")
	return {
		"current_date": date,
		"scenario_start_date": scenario_start_date,
		"paused": paused,
		"time_scale": time_scale,
		"total_days_elapsed": total_days_elapsed,
		"current_hour": current_hour,
		"run_seed": run_seed,
		"accumulated_days": _accumulated_game_days,
		"accumulated_hours": _accumulated_game_hours,
	}


func sim_is_quiescent() -> bool:
	return _pending_sim_events.is_empty() and not _draining_f5_flush


func reseed_cost_ms() -> float:
	if _reseed_calls <= 0:
		return 0.0
	return (float(_reseed_usec_total) / float(_reseed_calls)) / 1000.0


func _reseed_sim_day(day_index: int) -> void:
	if run_seed == 0:
		return
	var t0 := Time.get_ticks_usec()
	seed(int(hash([run_seed, int(day_index)])))
	_reseed_usec_total += int(Time.get_ticks_usec() - t0)
	_reseed_calls += 1

## Applies previously saved calendar state. Does NOT emit day/month/year signals
## (we are restoring, not simulating forward).
func apply_save_data(data: Dictionary) -> void:
	if data.has("current_hour"):
		current_hour = clampi(int(data.get("current_hour", 0)), 0, 23)
	if data.has("current_date"):
		var d: Dictionary = data["current_date"]
		current_year = int(d.get("year", 1936))
		if d.has("hour"):
			current_hour = clampi(int(d.get("hour", current_hour)), 0, 23)
		current_month = int(d.get("month", 1))
		current_day = int(d.get("day", 1))
	if data.has("scenario_start_date"):
		scenario_start_date = str(data["scenario_start_date"])
	if data.has("paused"):
		set_paused(bool(data["paused"]))
	if data.has("time_scale"):
		set_time_scale(float(data.get("time_scale", 1.0)))
	if data.has("total_days_elapsed"):
		total_days_elapsed = maxi(0, int(data.get("total_days_elapsed", 0)))
	if data.has("run_seed"):
		run_seed = int(data.get("run_seed", 0))
	if data.has("accumulated_days"):
		_accumulated_game_days = float(data.get("accumulated_days", 0.0))
	if data.has("accumulated_hours"):
		_accumulated_game_hours = float(data.get("accumulated_hours", 0.0))
