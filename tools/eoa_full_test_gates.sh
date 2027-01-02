#!/usr/bin/env bash
# EOA full-test machine gates (world_accurate ~3520 post US+RoW sparse).
# Exit 0 only if every required step passes. Soft 30fps FAIL is not a gate.
#
# Usage (from repo root):
#   tools/eoa_full_test_gates.sh
#   tools/eoa_full_test_gates.sh --quick      # pure python, plus garrison, ink, campaign save, autosave, orders-perf1 (a–f one boot, g own boot), audio, stability, victory, settings, first20-p2 strip press, ai-prod1, dr1 menu-load, dr1 esc, dr1 title, dr2 attack readout, dr3 supply readout, dr4 nation hints, dr4 focus tidy, dad build, jap guide, ita guide, history briefing, opening decisions 4b, 4c walkthrough, b4 dark gaps, notification log, province construction, province build/alerts/posture UX, m1 rc2 ui polish, t0-4 agents/province panel, t0-3 map render clamp, t1-4 global ui polish, t0-2 ui input z-order, t0-5 unit cards / march / supply, t1-2 production/shipyard ui, t1-3 alerts/tech/diplo, research rules D1, t1-5 agents caps/tech missions, t1-1 starting ports/airfields, ui scale/readability, national meters (Stab/War/Asc/Mandate), rc5 panel tooltip ux, forge wave1 4k ui polish, pause esc edge-pan, forge wave2 production logistics, forge wave3 leaders/tech/agents/diplomacy, mods loader 1, mods schema 1, ai production 1
#   tools/eoa_full_test_gates.sh --with-perf  # also map-tick perf sample
#   tools/eoa_full_test_gates.sh --log DIR    # write logs under DIR (plus eoa-gates-step-timings.json)
#
# --quick launches HeadlessGarrison1Test, HeadlessAiWar1Test, HeadlessCl1SiegeHold1Test, HeadlessInkTooltips0Test, HeadlessCampaignSave1Test, HeadlessAutosave1Test, HeadlessOrdersPerf1Test (DR2-FU-10: cases a–f share one Godot process and free OrderCommandPanel between cases, so each case still opens a fresh panel; case g stays its own process for DesignManager cache invalidation with no panel; warm add_child budget is 620ms — typical 406–451 and loaded 510 pass, 1.5× typical high 676 fails; nothing moved out of --quick), HeadlessRttSmallfix1Test, HeadlessRttReset2Test, HeadlessRttInputLockup1Test, HeadlessAudio1Test, HeadlessAudio2Test, HeadlessStabilityJustice1Test, HeadlessVictoryPaths1Test, HeadlessSettingsToggles1Test, HeadlessFirst20P2StripPressTest, then FIRST20-UX-WAR Open fight / Justify / March, then HeadlessSearchHotkey1Test (r1 isolation + r2 click-focus / RtT AAR + r3 inspector-open / first-SOV click), then HeadlessTutorial1Test, then HeadlessAiProd1Test, then HeadlessDr1MenuLoadTest, HeadlessDr1EscTest, HeadlessDr1TitleTest, then HeadlessDr2AttackReadoutTest, then HeadlessDr3SupplyReadoutTest, then HeadlessDr4NationHintsTest, then HeadlessDr4FocusTidyTest, then HeadlessDadBuild1Test, then HeadlessJapGuide1Test, then HeadlessItaGuide1Test, then HeadlessHistoryBriefing1Test, then HeadlessOpeningDecisions4bTest, then HeadlessFirstSessionWalkthrough4cTest, then HeadlessB4DarkGaps1Test, then HeadlessNotificationLog1Test, then HeadlessProvinceConstruction1Test, then HeadlessProvinceBuildAlertsPostureUxTest, then HeadlessM1Rc2UiPolishTest, then HeadlessT04AgentsProvincePanelTest, then HeadlessT03MapRenderClampTest, then HeadlessT14GlobalUiPolishTest, then HeadlessT02UiInputZOrderTest, then HeadlessT05UnitCardMarchSupplyTest, then HeadlessT12ProductionShipyardUiTest, then HeadlessT13AlertsTechDiploTest, then HeadlessResearchCompletionUxTest, then HeadlessNavalAirCardAndAdvisorPolishTest, then HeadlessWave1FourKUiPolishTest, then HeadlessPauseMenuEdgePanTest, then HeadlessWave2ProductionLogisticsTest, then HeadlessWave3LeadersTechAgentsDiplomacyTest, then HeadlessT15AgentsCapsTechMissionsTest, then HeadlessT11StartingPortsAirfieldsTest, then HeadlessUiScaleReadabilityTest, then HeadlessNationalMeters1Test, then HeadlessRc5PanelTooltipUxTest, then HeadlessModsLoader1Test, then HeadlessModsSchema1Test, then HeadlessAiProduction1Test.
# DR2-FU-10 moved nothing out of --quick. test_eng_map_finish2.test_map_integrity_not_up still runs here; its invalid-polygon assert scans only the ids it checks (same predicate; full-board scan remains the default of count_invalid_polygons). The full gate (no --quick) still does not launch HeadlessOrdersPerf1Test or HeadlessGarrison1Test.
# Full path (no --quick) runs full_board_invalid_polygons before Godot: count_invalid_polygons on the whole board (no only_ids), ceiling 58. That step is not in --quick. A higher count fails; a lower count warns and the step still passes.
# Full path also runs launch_campaign_save1_identity (MW200 SaveStateHash identity + 60-day twin).
# Full path calls tools/run_godot.sh, which exits 1 immediately if no binary
# is found (fail-closed; it must not hang).
# NE board/QC needs numpy+Pillow: pip install -r tools/map_generation/requirements.txt
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# Prefer a local venv so numpy/Pillow do not require system Python or sudo.
if [[ -x "$ROOT/tools/map_generation/.venv/bin/python" ]]; then
  PYTHON="$ROOT/tools/map_generation/.venv/bin/python"
else
  PYTHON=python3
fi

QUICK=0
WITH_PERF=0
LOG_DIR=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --quick) QUICK=1; shift ;;
    --with-perf) WITH_PERF=1; shift ;;
    --log)
      LOG_DIR="$2"
      shift 2
      ;;
    -h|--help)
      sed -n '2,17p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown arg: $1" >&2
      exit 2
      ;;
  esac
done

if [[ -n "$LOG_DIR" ]]; then
  mkdir -p "$LOG_DIR"
fi

log() { echo "[eoa-gates] $*"; }
log "python=$PYTHON"

# Per-step wall times (GATES-TIMING-1). Existing STEP/OK/FAIL text is unchanged;
# TIME / TIMING SUMMARY / TIMING JSON lines are additive only.
TIMING_FILE="$(mktemp)"
_timing_now() {
  if [[ -n "${EPOCHREALTIME:-}" ]]; then
    printf '%s' "$EPOCHREALTIME"
  else
    date +%s.%N
  fi
}
_timing_elapsed() {
  awk -v s="$1" -v e="$2" 'BEGIN { printf "%.3f", (e + 0) - (s + 0) }'
}
_timing_json_path() {
  local stdout_target=""
  if [[ -n "$LOG_DIR" ]]; then
    printf '%s\n' "$LOG_DIR/eoa-gates-step-timings.json"
    return
  fi
  if [[ -n "${EOA_GATES_TIMING_JSON:-}" ]]; then
    printf '%s\n' "$EOA_GATES_TIMING_JSON"
    return
  fi
  stdout_target="$(readlink -f /proc/self/fd/1 2>/dev/null || true)"
  if [[ -n "$stdout_target" && -f "$stdout_target" ]]; then
    printf '%s\n' "$(dirname "$stdout_target")/eoa-gates-step-timings.json"
    return
  fi
  printf '%s\n' "$PWD/eoa-gates-step-timings.json"
}
emit_timing_report() {
  local json_path rc
  json_path="$(_timing_json_path)"
  set +e
  "$PYTHON" "$ROOT/tools/eoa_gates_step_timing.py" \
    --rows-file "$TIMING_FILE" \
    --json-out "$json_path"
  rc=$?
  set -e
  if [[ "$rc" -ne 0 ]]; then
    log "TIMING report skipped (formatter exit $rc)"
  fi
  rm -f "$TIMING_FILE"
}

# BEGIN quick engine lock wait
# Each --quick engine step holds one exclusive lock from acquisition through
# the end of that step. The inner step commands do not take the lock again.
QUICK_LOCK_STOPPED=0
QUICK_LOCK_REASON=""
QUICK_LOCK_FD=""
unset EOA_QUICK_GATE_LOCK_FD

quick_now_ms() { date +%s%3N; }

quick_release_lock() {
  local rc=0
  if [[ -n "$QUICK_LOCK_FD" ]]; then
    flock -u "$QUICK_LOCK_FD" || rc=$?
    exec {QUICK_LOCK_FD}>&-
    QUICK_LOCK_FD=""
  fi
  unset EOA_QUICK_GATE_LOCK_FD
  return "$rc"
}

# Exact executable or argv[0] basenames only. /proc preserves names longer
# than the 15-character limit of pgrep's process-name matching.
quick_external_engines() {
  "$PYTHON" - eoa-process-scan "$$" <<'PY'
import os, sys

home = os.environ.get("HOME", "")
candidates = [
    "Applications/Godot-4.7.1/Godot_v4.7.1-rc2_linux.x86_64",
    "Applications/Godot-4.7.1/godot",
    "Applications/godot-latest",
    "Applications/Godot-4.7/Godot_v4.7-stable_linux.x86_64",
]
names = {
    "godot", "Godot", "godot-latest",
    "Godot_v4.7.1-rc2_linux.x86_64",
    "Godot_v4.7.1-stable_linux.x86_64",
    "Godot_v4.7-stable_linux.x86_64",
    "EpochsOfAscendancy", "EpochsOfAscendancy.x86_64",
    "EpochsOfAscendancy.exe", "EpochsOfAscendancy.console.exe",
}
for candidate in candidates:
    path = os.path.join(home, candidate)
    names.add(os.path.basename(path))
    if os.path.exists(path):
        names.add(os.path.basename(os.path.realpath(path)))

gate = int(sys.argv[2])
parents, zombies = {}, set()
for entry in os.listdir("/proc"):
    if not entry.isdigit():
        continue
    pid = int(entry)
    try:
        with open("/proc/%d/stat" % pid, "rb") as f:
            data = f.read()
        fields = data[data.rfind(b")") + 2:].split()
        parents[pid] = int(fields[1])
        if fields[0] in (b"Z", b"X"):
            zombies.add(pid)
    except (FileNotFoundError, ProcessLookupError):
        continue

def owned(pid):
    seen = set()
    while pid and pid not in seen:
        if pid == gate:
            return True
        seen.add(pid)
        pid = parents.get(pid, 0)
    return False

found = []
for pid in sorted(parents):
    if pid in zombies or owned(pid):
        continue
    observed = set()
    try:
        exe = os.readlink("/proc/%d/exe" % pid)
        if exe.endswith(" (deleted)"):
            exe = exe[:-len(" (deleted)")]
        observed.add(os.path.basename(exe))
    except (FileNotFoundError, ProcessLookupError, PermissionError):
        pass
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            argv0 = os.fsdecode(f.read().split(b"\0", 1)[0])
        observed.add(os.path.basename(argv0))
        # Wine may store a Windows path in argv[0].
        if argv0.lower().endswith(".exe") and "\\" in argv0:
            observed.add(argv0.rsplit("\\", 1)[1])
    except (FileNotFoundError, ProcessLookupError, PermissionError):
        pass
    match = sorted(observed & names)
    if match:
        found.append("%d:%s" % (pid, match[0]))
print(" ".join(found))
PY
}

quick_lock_fail() {
  QUICK_LOCK_REASON="$2"
  quick_release_lock >/dev/null 2>&1 || true
  return 1
}

acquire_quick_engine_lock() {
  local step="$1"
  local limit="${EOA_GATES_LOCK_TIMEOUT:-1800}"
  local lock_file="${HOME}/.eoa_godot.lock"
  local start elapsed_ms waited rc announced=0 remaining_ms wait_time engines scan_rc
  QUICK_LOCK_REASON=""
  if [[ ! "$limit" =~ ^[0-9]{1,9}$ ]]; then
    log "FAIL $step LOCK_CONFIG_ERROR: invalid EOA_GATES_LOCK_TIMEOUT='$limit' (expected a non-negative integer number of seconds)"
    quick_lock_fail "$step" LOCK_CONFIG_ERROR
    return 1
  fi
  limit=$((10#$limit))
  if ! command -v flock >/dev/null 2>&1; then
    log "FAIL $step LOCK_TOOL_ERROR: flock command not found; install util-linux"
    QUICK_LOCK_REASON=LOCK_TOOL_ERROR
    return 1
  fi
  start=$(quick_now_ms)
  while true; do
    if ! { exec {QUICK_LOCK_FD}>>"$lock_file"; }; then
      QUICK_LOCK_FD=""
      log "FAIL $step LOCK_TOOL_ERROR: could not open engine lock $lock_file"
      QUICK_LOCK_REASON=LOCK_TOOL_ERROR
      return 1
    fi
    elapsed_ms=$(( $(quick_now_ms) - start ))
    remaining_ms=$(( limit * 1000 - elapsed_ms ))
    (( remaining_ms >= 0 )) || remaining_ms=0
    printf -v wait_time '%d.%03d' $((remaining_ms / 1000)) $((remaining_ms % 1000))

    # Announce contention without releasing a successfully acquired lock.
    rc=0
    flock -w 0 -E 75 "$QUICK_LOCK_FD" || rc=$?
    if [[ "$rc" -eq 75 && "$remaining_ms" -gt 0 ]]; then
      if [[ "$announced" -eq 0 ]]; then
        log "LOCK $step waiting for $lock_file (timeout ${limit}s)"
        announced=1
      fi
      rc=0
      flock -w "$wait_time" -E 75 "$QUICK_LOCK_FD" || rc=$?
    fi
    waited=$(( ($(quick_now_ms) - start) / 1000 ))
    if [[ "$rc" -eq 75 ]]; then
      log "LOCK $step timed out after waiting ${waited}s (EOA_GATES_LOCK_TIMEOUT=${limit}s): $lock_file is still busy; failing as GODOT_BUSY"
      quick_lock_fail "$step" GODOT_BUSY
      return 1
    elif [[ "$rc" -ne 0 ]]; then
      log "FAIL $step LOCK_TOOL_ERROR: flock failed on $lock_file (exit $rc)"
      quick_lock_fail "$step" LOCK_TOOL_ERROR
      return 1
    fi

    while true; do
      scan_rc=0
      engines=$(quick_external_engines) || scan_rc=$?
      waited=$(( ($(quick_now_ms) - start) / 1000 ))
      if [[ "$scan_rc" -ne 0 ]]; then
        log "FAIL $step PROCESS_CHECK_ERROR: could not scan running engine processes (exit $scan_rc)"
        quick_lock_fail "$step" PROCESS_CHECK_ERROR
        return 1
      fi
      if [[ -z "$engines" ]]; then
        # The fd remains open and locked throughout the engine step.
        export EOA_QUICK_GATE_LOCK_FD="$QUICK_LOCK_FD"
        if [[ "$announced" -eq 1 || "$step" == "headless_garrison1" ]]; then
          log "LOCK $step waited ${waited}s; holding $lock_file for this step, proceeding"
        fi
        return 0
      fi

      elapsed_ms=$(( $(quick_now_ms) - start ))
      if (( elapsed_ms >= limit * 1000 )); then
        log "LOCK $step timed out after waiting ${waited}s (EOA_GATES_LOCK_TIMEOUT=${limit}s): engine process still running ($engines); failing as GODOT_BUSY"
        quick_lock_fail "$step" GODOT_BUSY
        return 1
      fi
      log "LOCK $step waiting for engine process ($engines) (timeout ${limit}s)"
      announced=1
      # Do not block other lock users while an independent game is running.
      if ! quick_release_lock; then
        log "FAIL $step LOCK_TOOL_ERROR: could not release engine lock $lock_file"
        QUICK_LOCK_REASON=LOCK_TOOL_ERROR
        return 1
      fi
      while true; do
        sleep 0.2
        scan_rc=0
        engines=$(quick_external_engines) || scan_rc=$?
        if [[ "$scan_rc" -ne 0 || -z "$engines" ]]; then
          break
        fi
        elapsed_ms=$(( $(quick_now_ms) - start ))
        if (( elapsed_ms >= limit * 1000 )); then
          waited=$((elapsed_ms / 1000))
          log "LOCK $step timed out after waiting ${waited}s (EOA_GATES_LOCK_TIMEOUT=${limit}s): engine process still running ($engines); failing as GODOT_BUSY"
          QUICK_LOCK_REASON=GODOT_BUSY
          return 1
        fi
      done
      break
    done
  done
}
# END quick engine lock wait

run_step() {
  local name="$1"
  shift
  local quick_held=0
  if [[ "$QUICK" -eq 1 && "$name" == headless_* ]]; then
    if [[ "$QUICK_LOCK_STOPPED" -eq 1 ]]; then
      log "FAIL $name $QUICK_LOCK_REASON (previous engine lock or process check failed; not starting this step)"
      return 1
    fi
    if ! acquire_quick_engine_lock "$name"; then
      QUICK_LOCK_STOPPED=1
      log "FAIL $name $QUICK_LOCK_REASON"
      return 1
    fi
    quick_held=1
  fi
  log "STEP $name"
  local start_ts end_ts elapsed rc passed
  start_ts="$(_timing_now)"
  set +e
  if [[ -n "$LOG_DIR" ]]; then
    "$@" >"$LOG_DIR/${name}.log" 2>&1
    rc=$?
  else
    "$@"
    rc=$?
  fi
  set -e
  if [[ "$quick_held" -eq 1 ]]; then
    if ! quick_release_lock; then
      log "FAIL $name LOCK_TOOL_ERROR: could not release engine lock"
      QUICK_LOCK_STOPPED=1
      QUICK_LOCK_REASON=LOCK_TOOL_ERROR
      rc=1
    fi
  fi
  end_ts="$(_timing_now)"
  elapsed="$(_timing_elapsed "$start_ts" "$end_ts")"
  if [[ "$rc" -eq 0 ]]; then
    log "OK   $name"
    passed=true
  else
    if [[ -n "$LOG_DIR" ]]; then
      log "FAIL $name (see $LOG_DIR/${name}.log)"
    else
      log "FAIL $name"
    fi
    passed=false
  fi
  log "TIME $name ${elapsed}s passed=${passed}"
  printf '%s\t%s\t%s\n' "$name" "$elapsed" "$passed" >>"$TIMING_FILE"
  return "$rc"
}

# The three allowed signatures below are pre-existing errors from title-scene
# reloads (present on cb333d15 before the fix), tracked as backlog. Match each
# error message together with the file and function on the following line.
# Used only by headless_prod_reset1_live_clock_load (quick and full gates).
# Any other SCRIPT ERROR still fails this step.
prod_reset1_check_script_errors() {
  awk '
    BEGIN {
      q = sprintf("%c", 39)
      root = "SCRIPT ERROR: Invalid access to property or key " q "root" q " on a base object of type " q "null instance" q "."
      frame = "SCRIPT ERROR: Invalid access to property or key " q "process_frame" q " on a base object of type " q "null instance" q "."
    }
    function matches_at(line, expected,    s, prefix) {
      s = line
      sub(/^[[:space:]]+/, "", s)
      prefix = "at: " expected ":"
      if (index(s, prefix) != 1) return 0
      return substr(s, length(prefix) + 1) ~ /^[0-9]+\)$/
    }
    {
      if (have_pending) {
        allowed = 0
        if (pending == root && (matches_at($0, "MapRenderer._supply_manager (res://scripts/map/MapRenderer.gd") || matches_at($0, "MapRenderer._setup_weather_overlay_layer (res://scripts/map/MapRenderer.gd"))) allowed = 1
        if (pending == frame && matches_at($0, "_ready (res://scripts/core/TestRunner.gd")) allowed = 1
        if (!allowed) {
          print pending
          bad = 1
          if (!index($0, "SCRIPT ERROR")) print $0
        }
        have_pending = 0
      }
      if (index($0, "SCRIPT ERROR")) {
        pending = $0
        have_pending = 1
      }
    }
    END {
      if (have_pending) {
        print pending
        bad = 1
      }
      exit bad ? 1 : 0
    }
  ' "$1"
}

FAILED=0
fail() { FAILED=1; }

# --- Pure / unit gates (always) ---
# Missing numpy/Pillow used to traceback inside the 167-test dump; fail clearly first.
if ! "$PYTHON" -c "import numpy, PIL" >/dev/null 2>&1; then
  log "FAIL numpy/Pillow missing — NE board QC (test_world_accurate_board + map_accuracy_qc) cannot run"
  log "  install (venv, no sudo): python3 -m venv tools/map_generation/.venv && tools/map_generation/.venv/bin/pip install -r tools/map_generation/requirements.txt"
  log "  or user pip if allowed:  python3 -m pip install --user -r tools/map_generation/requirements.txt"
  fail
fi

run_step unit_board_play_path \
  "$PYTHON" -m unittest \
    tools.map_generation.tests.test_world_accurate_board \
    tools.map_generation.tests.test_row_sparse_density_product \
    tools.map_generation.tests.test_us_state_province_density_product \
    tools.map_generation.tests.test_great_lakes_water_province_product \
    tools.map_generation.tests.test_maginot_land_uniformity_product \
    tools.map_generation.tests.test_gibraltar_island_land_product \
    tools.map_generation.tests.test_seas_coarsen_feed4_product \
    tools.map_generation.tests.test_hong_kong_island_land_product \
    tools.map_generation.tests.test_caribbean_island_sizing_feed6_product \
    tools.map_generation.tests.test_flanders_nord_land_uniformity_product \
    tools.map_generation.tests.test_seas_coarsen_feed8_ligurian_product \
    tools.map_generation.tests.test_se_england_shire_land_uniformity_product \
    tools.map_generation.tests.test_ix1_road_spine_product \
    tools.map_generation.tests.test_rx1_rhine_crossing_product \
    tools.map_generation.tests.test_oldmap_turkey_mask_product \
    tools.map_generation.tests.test_nation_tags1 \
    tools.map_generation.tests.test_gap_china2_geom \
    tools.map_generation.tests.test_gap_ussr_west2 \
    tools.map_generation.tests.test_gap_europe_resid1 \
    tools.map_generation.tests.test_gap_fra1 \
    tools.map_generation.tests.test_gap_eng1 \
    tools.map_generation.tests.test_eng_finish \
    tools.map_generation.tests.test_eng_map_finish2 \
    tools.map_generation.tests.test_canada_holes \
    tools.map_generation.tests.test_canada_residual_faces \
    tools.map_generation.tests.test_gap_jap1 \
    tools.map_generation.tests.test_jap_followups1 \
    tools.map_generation.tests.test_world_accurate_capital_pick_product \
    tools.map_generation.tests.test_world_accurate_strategic_and_assault \
    tools.map_generation.tests.test_world_accurate_multi_front_and_deploy \
    tools.map_generation.tests.test_ownership_mapmode_readability_product \
    tools.map_generation.tests.test_map_war_path_surface_product \
    tools.map_generation.tests.test_map_states_mapmode_product \
    tools.map_generation.tests.test_map_mode_toolbar_active_product \
    tools.map_generation.tests.test_first20_p2_unit_lod_product \
    tools.map_generation.tests.test_first20_p2_mapmode_toggle_product \
    tools.map_generation.tests.test_map_state_labels_surface_product \
    tools.map_generation.tests.test_map_nation_label_landmass_product \
    tools.map_generation.tests.test_map_live_border_fronts_surface_product \
    tools.map_generation.tests.test_map_supply_corridor_product \
    tools.map_generation.tests.test_map_t0_3_render_clamp_product \
    tools.map_generation.tests.test_map_supply_hub_brief_product \
    tools.map_generation.tests.test_hoi_full_test_gap_matrix_product \
    tools.map_generation.tests.test_first_session_play_surface_product \
    tools.map_generation.tests.test_first_session_hotkeys_product \
    tools.map_generation.tests.test_first_session_readability_product \
    tools.map_generation.tests.test_smoke_pan_esc_product \
    tools.map_generation.tests.test_settle_title_product \
    tools.map_generation.tests.test_agent_portrait_filedialog_product \
    tools.map_generation.tests.test_first_session_assault_surface_product \
    tools.map_generation.tests.test_order_panel_play_strip_product \
    tools.map_generation.tests.test_unit_centric_pick_product \
    tools.map_generation.tests.test_unit_counter_chrome_product \
    tools.map_generation.tests.test_unit_own_land_march_product \
    tools.map_generation.tests.test_unit_multi_day_battle_product \
    tools.map_generation.tests.test_land_battle_bubble_product \
    tools.map_generation.tests.test_unit_card_assign_product \
    tools.map_generation.tests.test_interactive_multi_ai_day_product \
    tools.map_generation.tests.test_land_combat_power_product \
    tools.map_generation.tests.test_land_battle_reinforce_product \
    tools.map_generation.tests.test_land_battle_attrition_product \
    tools.map_generation.tests.test_unit_card_combat_strip_product \
    tools.map_generation.tests.test_unit_card_fill_toe_visibility_product \
    tools.map_generation.tests.test_land_battle_depth_product \
    tools.map_generation.tests.test_land_battle_encircle_product \
    tools.map_generation.tests.test_land_battle_stance_product \
    tools.map_generation.tests.test_play_next_hook_product \
    tools.map_generation.tests.test_map_factory_shortage_surface_product \
    tools.map_generation.tests.test_map_agent_presence_product \
    tools.map_generation.tests.test_land_battle_aar_product \
    tools.map_generation.tests.test_land_battle_ai_init_product \
    tools.map_generation.tests.test_land_war_save_product \
    tools.map_generation.tests.test_land_battle_ai_campaign_product \
    tools.map_generation.tests.test_unit_recovery_replenish_product \
    tools.map_generation.tests.test_living_unit_order_loop_product \
    tools.map_generation.tests.test_designer_field_map_unit_product \
    tools.map_generation.tests.test_unit_design_creator_loop_product \
    tools.map_generation.tests.test_unit_organize_queue_product \
    tools.map_generation.tests.test_unit_living_story_product \
    tools.map_generation.tests.test_unit_composition_combat_product \
    tools.map_generation.tests.test_equipment_flow_product \
    tools.map_generation.tests.test_era_resource_deposits_product \
    tools.map_generation.tests.test_resource_icon_lod \
    tools.map_generation.tests.test_map_resources_mapmode_product \
    tools.map_generation.tests.test_fac1a_airfield_icons \
    tools.map_generation.tests.test_startup_parity_inventory \
    tools.map_generation.tests.test_opening_decisions_product \
    tools.map_generation.tests.test_t11_starting_ports_airfields \
    -v || fail

run_step unit_save_path \
  "$PYTHON" -m unittest \
    tools.map_generation.tests.test_world_accurate_campaign_feel.TestWorldAccurateCampaignD3 \
    tools.map_generation.tests.test_save_browser_campaign_product \
    tools.map_generation.tests.test_save_resume_primary_command_product \
    tools.map_generation.tests.test_autosave_session_primary_command_product \
    tools.map_generation.tests.test_long_session_save_product \
    tools.map_generation.tests.test_infra_ai_invest_product \
    tools.map_generation.tests.test_calendar_autosave_product \
    tools.map_generation.tests.test_perf4_daily_sim_tick_product \
    -v || fail

run_step map_qc \
  "$PYTHON" tools/map_generation/scripts/map_accuracy_qc.py \
    --dir data/provinces_world_accurate --min-land-hit 0.985 || fail

run_step hoi_matrix_product \
  "$PYTHON" -c "
import sys
sys.path.insert(0, 'tools/map_generation/lib')
from hoi_full_test_gap_matrix_product import build_hoi_full_test_gap_matrix_product
p = build_hoi_full_test_gap_matrix_product()
print(p.get('summary'))
assert p.get('ok') is True, p
assert int(p.get('open_p0_n')) == 0, p
print('open_p0_n=0 landed=%s' % p.get('landed_n'))
" || fail

run_step air_physics_p1 \
  "$PYTHON" -m unittest tools.map_generation.tests.test_air_physics_p1_product -v || fail

run_step starting_queues_1936 \
  "$PYTHON" -m unittest tools.map_generation.tests.test_starting_queues_1936 -v || fail

run_step tech_prereq_integrity \
  "$PYTHON" -m unittest tools.map_generation.tests.test_tech_prereq_integrity -v || fail

run_step t11_starting_ports_airfields \
  "$PYTHON" -m unittest tools.map_generation.tests.test_t11_starting_ports_airfields -v || fail

if [[ "$QUICK" -eq 1 ]]; then
    run_step headless_garrison1 env \
      XDG_DATA_HOME="$(mktemp -d)" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessGarrison1Test.gd || fail
    run_step headless_ai_war1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessAiWar1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_ai_war1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_ai_war1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_cl1_siege_hold1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessCl1SiegeHold1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_cl1_siege_hold1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_cl1_siege_hold1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_ink_tooltips0 env \
      XDG_DATA_HOME="$(mktemp -d)" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessInkTooltips0Test.gd || fail
    run_step headless_campaign_save1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessCampaignSave1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_campaign_save1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_campaign_save1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_autosave1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessAutosave1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_autosave1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_autosave1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    # HeadlessOrdersPerf1Test (DR2-FU-10): cases a–f share one Godot boot.
    # The test frees OrderCommandPanel between those cases, so each case still
    # starts with no live panel (same measurement entry as one process per case).
    # Case g stays a second process: DesignManager cache invalidation, no panel.
    # Nothing moved out of --quick. Full gate does not launch this test.
    # Batch cap 240s; g cap 400s; --kill-after=10 SIGKILL backstop.
    # In-test watchdog still hard-kills a hung step at 120s (300s for g revoke).
    run_step headless_orders_perf1 bash -c '
      [[ -n "${EOA_QUICK_GATE_LOCK_FD:-}" && -e "/proc/self/fd/${EOA_QUICK_GATE_LOCK_FD:-none}" ]] || exit 1
      nfail=0
      failed_cases=""
      leftover_godot() {
        ps -eo pid=,args= | awk "/HeadlessOrdersPerf1Test\\.gd/ && /[Gg]odot/ && !/awk/ && !/eoa_full_test_gates/ {print \$1}"
      }
      run_one() {
        local case="$1"
        local cap="$2"
        local xdg log code leftover case_fail
        xdg=$(mktemp -d)
        log=$(mktemp)
        echo "[eoa-gates] headless_orders_perf1 case=$case cap=${cap}s"
        set +e
        XDG_DATA_HOME="$xdg" timeout --kill-after=10 "$cap" \
          tools/run_godot.sh --headless --path . \
          -s res://scripts/core/HeadlessOrdersPerf1Test.gd \
          -- --case="$case" >"$log" 2>&1
        code=$?
        set -e
        cat "$log"
        leftover=$(leftover_godot)
        case_fail=0
        if [ -n "$leftover" ]; then
          echo "[eoa-gates] FAIL headless_orders_perf1 leftover godot after case=$case pids=$leftover"
          kill -9 $leftover 2>/dev/null || true
          case_fail=1
        fi
        if grep -q "SCRIPT ERROR" "$log"; then
          echo "[eoa-gates] FAIL headless_orders_perf1 case=$case SCRIPT ERROR"
          case_fail=1
        fi
        if ! grep -q "RESULT=PASS" "$log"; then
          case_fail=1
        fi
        if [ "$code" -ne 0 ]; then
          case_fail=1
        fi
        if [ "$case_fail" -eq 1 ]; then
          nfail=$((nfail + 1))
          if [ -n "$failed_cases" ]; then
            failed_cases="${failed_cases},${case}"
          else
            failed_cases="$case"
          fi
          echo "HeadlessOrdersPerf1Test: case=$case FAIL (code=$code)"
        else
          echo "HeadlessOrdersPerf1Test: case=$case PASS"
        fi
      }
      run_one "a,b,c,d,e,f" 240
      run_one g 400
      if [ "$nfail" -eq 0 ]; then
        echo "HeadlessOrdersPerf1Test: RESULT=PASS failures=0 cases_failed=[]"
        exit 0
      fi
      echo "HeadlessOrdersPerf1Test: RESULT=FAIL failures=$nfail cases_failed=[$failed_cases]"
      exit 1
    ' || fail
    run_step headless_rtt_smallfix1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessRttSmallfix1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_rtt_smallfix1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_rtt_smallfix1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_rtt_reset2 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessRttReset2Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_rtt_reset2 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_rtt_reset2 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_rtt_input_lockup1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessRttInputLockup1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_rtt_input_lockup1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessRttInputLockup1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_rtt_input_lockup1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_audio1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessAudio1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_audio1 SCRIPT ERROR"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_audio2 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --audio-driver Dummy --path . \
        -s res://scripts/core/HeadlessAudio2Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_audio2 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_audio2 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_stability_justice1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessStabilityJustice1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_stability_justice1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_stability_justice1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_victory_paths1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessVictoryPaths1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_victory_paths1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_victory_paths1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_settings_toggles1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessSettingsToggles1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_settings_toggles1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_settings_toggles1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_first20_p2_strip_press bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1024x720 \
        -s res://scripts/core/HeadlessFirst20P2StripPressTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_p2_strip_press SCRIPT ERROR"
        exit 1
      fi
      if grep -qE "freed or unreferenced|Cannot convert argument" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_p2_strip_press freed-object"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_p2_strip_press missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_first20_ux_war_open_fight bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessFirst20UxWarOpenFightTargetTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_ux_war_open_fight SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_ux_war_open_fight missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_first20_ux_war_justify bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessFirst20UxWarJustifyVisibilityTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_ux_war_justify SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_ux_war_justify missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_first20_ux_war_march bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessFirst20UxWarMarchArmTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_ux_war_march SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_first20_ux_war_march missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_search_hotkey1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessSearchHotkey1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_search_hotkey1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_search_hotkey1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_tutorial1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessTutorial1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_tutorial1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_tutorial1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_input_polish1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessInputPolish1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_input_polish1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_input_polish1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_ai_prod1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessAiProd1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_ai_prod1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessAiProd1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_ai_prod1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_dr1_menu_load bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessDr1MenuLoadTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_dr1_menu_load SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessDr1MenuLoadTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_dr1_menu_load missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_dr1_esc bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessDr1EscTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_dr1_esc SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessDr1EscTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_dr1_esc missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_dr1_title bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessDr1TitleTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_dr1_title SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessDr1TitleTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_dr1_title missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_dr2_attack_readout bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessDr2AttackReadoutTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_dr2_attack_readout SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessDr2AttackReadoutTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_dr2_attack_readout missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_dr3_supply_readout bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessDr3SupplyReadoutTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_dr3_supply_readout SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessDr3SupplyReadoutTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_dr3_supply_readout missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_dr4_nation_hints bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessDr4NationHintsTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_dr4_nation_hints SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessDr4NationHintsTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_dr4_nation_hints missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_dr4_focus_tidy bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessDr4FocusTidyTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_dr4_focus_tidy SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessDr4FocusTidyTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_dr4_focus_tidy missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_dad_build1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessDadBuild1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_dad_build1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessDadBuild1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_dad_build1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_jap_guide1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessJapGuide1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_jap_guide1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessJapGuide1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_jap_guide1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_ita_guide1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessItaGuide1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_ita_guide1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessItaGuide1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_ita_guide1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_history_briefing1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessHistoryBriefing1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_history_briefing1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessHistoryBriefing1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_history_briefing1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_opening_decisions4b bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessOpeningDecisions4bTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_opening_decisions4b SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessOpeningDecisions4bTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_opening_decisions4b missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_first_session_walkthrough_4c bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessFirstSessionWalkthrough4cTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_first_session_walkthrough_4c SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessFirstSessionWalkthrough4cTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_first_session_walkthrough_4c missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_b4_dark_gaps1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessB4DarkGaps1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_b4_dark_gaps1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessB4DarkGaps1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_b4_dark_gaps1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_notification_log1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessNotificationLog1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_notification_log1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessNotificationLog1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_notification_log1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_province_construction1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessProvinceConstruction1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_province_construction1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessProvinceConstruction1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_province_construction1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_province_build_alerts_posture_ux bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessProvinceBuildAlertsPostureUxTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_province_build_alerts_posture_ux SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessProvinceBuildAlertsPostureUxTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_province_build_alerts_posture_ux missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_m1_rc2_ui_polish bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessM1Rc2UiPolishTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_m1_rc2_ui_polish SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessM1Rc2UiPolishTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_m1_rc2_ui_polish missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t04_agents_province_panel bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessT04AgentsProvincePanelTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t04_agents_province_panel SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT04AgentsProvincePanelTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t04_agents_province_panel missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t0_3_map_render_clamp bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessT03MapRenderClampTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t0_3_map_render_clamp SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT03MapRenderClampTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t0_3_map_render_clamp missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t14_global_ui_polish bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessT14GlobalUiPolishTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t14_global_ui_polish SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT14GlobalUiPolishTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t14_global_ui_polish missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t02_ui_input_z_order bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessT02UiInputZOrderTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t02_ui_input_z_order SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT02UiInputZOrderTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t02_ui_input_z_order missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t05_unit_card_march_supply bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessT05UnitCardMarchSupplyTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t05_unit_card_march_supply SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT05UnitCardMarchSupplyTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t05_unit_card_march_supply missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t12_production_shipyard_ui bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessT12ProductionShipyardUiTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t12_production_shipyard_ui SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT12ProductionShipyardUiTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t12_production_shipyard_ui missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t13_alerts_tech_diplo bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessT13AlertsTechDiploTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t13_alerts_tech_diplo SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT13AlertsTechDiploTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t13_alerts_tech_diplo missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_research_completion_ux bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessResearchCompletionUxTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_research_completion_ux SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessResearchCompletionUxTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_research_completion_ux missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_naval_air_card_advisor_polish bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessNavalAirCardAndAdvisorPolishTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_naval_air_card_advisor_polish SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessNavalAirCardAndAdvisorPolishTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_naval_air_card_advisor_polish missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_wave1_4k_ui_polish bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessWave1FourKUiPolishTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_wave1_4k_ui_polish SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessWave1FourKUiPolishTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_wave1_4k_ui_polish missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_pause_menu_edge_pan bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessPauseMenuEdgePanTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_pause_menu_edge_pan SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessPauseMenuEdgePanTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_pause_menu_edge_pan missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_wave2_production_logistics bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessWave2ProductionLogisticsTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_wave2_production_logistics SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessWave2ProductionLogisticsTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_wave2_production_logistics missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_wave3_leaders_tech_agents_diplomacy bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessWave3LeadersTechAgentsDiplomacyTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_wave3_leaders_tech_agents_diplomacy SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessWave3LeadersTechAgentsDiplomacyTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_wave3_leaders_tech_agents_diplomacy missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t15_agents_caps_tech_missions bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessT15AgentsCapsTechMissionsTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t15_agents_caps_tech_missions SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT15AgentsCapsTechMissionsTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t15_agents_caps_tech_missions missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_t11_starting_ports_airfields bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessT11StartingPortsAirfieldsTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_t11_starting_ports_airfields SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessT11StartingPortsAirfieldsTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_t11_starting_ports_airfields missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_ui_scale_readability bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessUiScaleReadabilityTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_ui_scale_readability SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessUiScaleReadabilityTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_ui_scale_readability missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_national_meters_1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessNationalMeters1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_national_meters_1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessNationalMeters1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_national_meters_1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_rc5_panel_tooltip_ux bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . --resolution 1280x800 \
        -s res://scripts/core/HeadlessRc5PanelTooltipUxTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_rc5_panel_tooltip_ux SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessRc5PanelTooltipUxTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_rc5_panel_tooltip_ux missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_mods_loader1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessModsLoader1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_loader1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessModsLoader1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_loader1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_mods_schema1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessModsSchema1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_schema1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessModsSchema1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_schema1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_ai_research1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessAiResearch1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_ai_research1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessAiResearch1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_ai_research1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_ai_production1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessAiProduction1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_ai_production1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessAiProduction1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_ai_production1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_research_rules_d1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessResearchRulesD1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_research_rules_d1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessResearchRulesD1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_research_rules_d1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_rsd1_play_fix1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessRsD1PlayFix1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_rsd1_play_fix1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessRsD1PlayFix1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_rsd1_play_fix1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_rsd1_play_fix2 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessRsD1PlayFix2Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_rsd1_play_fix2 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessRsD1PlayFix2Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_rsd1_play_fix2 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail

    run_step headless_production_once1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessProductionOnce1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_production_once1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessProductionOnce1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_production_once1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_production_order1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessProductionOrder1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_production_order1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessProductionOrder1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_production_order1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_production_double_advance1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessProductionDoubleAdvance1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_production_double_advance1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessProductionDoubleAdvance1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_production_double_advance1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_production_new_campaign1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessProductionNewCampaign1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_production_new_campaign1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessProductionNewCampaign1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_production_new_campaign1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    export -f prod_reset1_check_script_errors
    run_step headless_prod_reset1_live_clock_load bash -c '
      for sw in 0 1; do
        log=$(mktemp)
        echo "[eoa-gates] headless_prod_reset1_live_clock_load EOA_AI_PRODUCTION=$sw"
        XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
          env EOA_UNIT_ORDER_QA=1 EOA_LIVE_F5_EQUIV=1 EOA_AI_PRODUCTION="$sw" tools/run_godot.sh --headless --path . \
          -s res://scripts/core/HeadlessProdReset1LiveClockLoadTest.gd >"$log" 2>&1
        code=$?
        cat "$log"
        if ! prod_reset1_check_script_errors "$log"; then
          echo "[eoa-gates] FAIL headless_prod_reset1_live_clock_load (switch=$sw) SCRIPT ERROR"
          exit 1
        fi
        if ! grep -q "HeadlessProdReset1LiveClockLoadTest: RESULT=PASS" "$log"; then
          echo "[eoa-gates] FAIL headless_prod_reset1_live_clock_load (switch=$sw) missing RESULT=PASS"
          exit 1
        fi
        if [ "$code" -ne 0 ]; then
          exit "$code"
        fi
      done
    ' || fail
    export -nf prod_reset1_check_script_errors
    run_step headless_mods_priority1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessModsPriority1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_priority1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessModsPriority1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_priority1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_mods_priority1b bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessModsPriority1bTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_priority1b SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessModsPriority1bTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_priority1b missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_mods_ui2 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessModsUi2Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_ui2 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessModsUi2Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_ui2 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
    run_step headless_mods_ui2_fix1 bash -c '
      log=$(mktemp)
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
        tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessModsUi2Fix1Test.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if grep -q "SCRIPT ERROR" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_ui2_fix1 SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessModsUi2Fix1Test: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_mods_ui2_fix1 missing RESULT=PASS"
        exit 1
      fi
      exit "$code"
    ' || fail
  if [[ "$FAILED" -eq 0 ]]; then
    log "ALL PASSED (quick)"
    emit_timing_report
    exit 0
  fi
  log "FAILED (quick)"
  emit_timing_report
  exit 1
fi

# POLY-SCAN-NIGHTLY: full-board invalid-polygon ceiling. Not a --quick step.
# unit_board_play_path still runs test_eng_map_finish2, which scans only the
# ids that assert names. This step calls count_invalid_polygons with no
# only_ids. Count above 58 fails. A drop prints a warning and still passes.
run_step full_board_invalid_polygons \
  "$PYTHON" -m unittest \
    tools.map_generation.tests.test_full_board_invalid_polygons -v || fail

# --- Godot headless (full) ---
if [[ ! -x tools/run_godot.sh ]]; then
  log "WARN: tools/run_godot.sh missing; skipping Godot steps"
else
  run_step headless_ink_tooltips0 env \
    XDG_DATA_HOME="$(mktemp -d)" \
    tools/run_godot.sh --headless --path . \
    -s res://scripts/core/HeadlessInkTooltips0Test.gd || fail

  run_step headless_campaign_save1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessCampaignSave1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_campaign_save1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_campaign_save1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_autosave1 env \
    XDG_DATA_HOME="$(mktemp -d)" \
    tools/run_godot.sh --headless --path . \
    -s res://scripts/core/HeadlessAutosave1Test.gd || fail

  # CAMPAIGN-SAVE-1 P1: MW200 identity hash + 60-day twin + mutants (~110s).
  # Too heavy for --quick; this is the standing full-gate check.
  # AI-WAR-1 freeze: identity d22b87cf / twin-end 7abd07c2 (was a7b5bcd8 / d3340ab2 / 5a318137).
  # Seed 20fe9063 unchanged. Mutants drop_marches 4a9c21e5, drop_wars 43e14082.
  run_step launch_campaign_save1_identity \
    tools/eoa_campaign_save1_identity.sh || fail

  run_step launch_pick \
    tools/run_godot.sh --headless -s res://tools/map_manager_pick_harness_accurate.gd || fail

  if [[ -n "$LOG_DIR" ]] && [[ -f "$LOG_DIR/launch_pick.log" ]]; then
    if grep -q 'SCRIPT ERROR' "$LOG_DIR/launch_pick.log"; then
      log "FAIL launch_pick has SCRIPT ERROR"
      FAILED=1
    fi
    if ! grep -q 'ok=true' "$LOG_DIR/launch_pick.log"; then
      log "FAIL launch_pick missing ok=true"
      FAILED=1
    fi
  fi

  run_step launch_assault \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessWorldAccurateMultiFrontAssaultTest.gd || fail

  run_step launch_unit_order \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessWorldAccurateUnitOrderLoopTest.gd || fail

  run_step launch_mv1_march_preview \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessMv1MarchPreviewTest.gd || fail

  run_step launch_oridiom1b_march_cost \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessOrIdiom1bMarchCostTest.gd || fail

  run_step launch_rh1_resource_glyphs \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRh1ResourceGlyphMapModeTest.gd || fail

  run_step launch_fac1a_airfield_icons \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessFac1aAirfieldIconTest.gd || fail

  run_step launch_fac1a_hit_geometry \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessFac1aHitGeometryTest.gd || fail

  run_step launch_fac1a_pan_icons \
    tools/run_godot.sh --headless --resolution 1280x740 -s res://scripts/core/HeadlessFac1aPanIconsTest.gd || fail

  run_step launch_fac1a_hover_cache \
    tools/run_godot.sh --headless --resolution 1280x740 -s res://scripts/core/HeadlessFac1aHoverCacheTest.gd || fail

  run_step launch_perf2_fleet_refresh_budget \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessPerf2FleetRefreshBudgetTest.gd || fail

  run_step launch_perf3_supply_toggle \
    tools/run_godot.sh --headless --resolution 1280x740 -s res://scripts/core/HeadlessPerf3SupplyToggleTest.gd || fail

  run_step launch_perf5_legend_day_tick \
    tools/run_godot.sh --headless --resolution 1280x740 -s res://scripts/core/HeadlessPerf5LegendDayTickTest.gd || fail
  run_step launch_perf5_supply_overlay_fresh \
    tools/run_godot.sh --headless --resolution 1280x740 -s res://scripts/core/HeadlessPerf5SupplyOverlayFreshTest.gd || fail

  run_step launch_render1_supply_ring_mesh \
    tools/run_godot.sh --headless --resolution 1280x740 -s res://scripts/core/HeadlessRender1SupplyRingMeshTest.gd || fail
  run_step launch_render1_prebuild_roles \
    tools/eoa_render1_prebuild_role.sh || fail
  run_step launch_render1_draw_guard \
    tools/eoa_render1_draw_guard.sh || fail
  run_step launch_render1_live_cold \
    tools/eoa_render1_live_cold_guard.sh || fail

  run_step launch_mv1b_input_gate \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessMv1bInputGateTest.gd || fail

  run_step launch_ix1_mandate_gate \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessIx1RoadSpineMandateGateTest.gd || fail

  run_step launch_ix1_day_tick \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessIx1RoadSpineDayTickTest.gd || fail

  run_step launch_perf4_daily_sim_tick \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessPerf4DailySimTickTest.gd || fail

  run_step launch_perf4_interactive_multi_ai \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessPerf4InteractiveMultiAiTest.gd || fail

  run_step launch_perf6_day_roll \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessPerf6DayRollTest.gd || fail

  run_step launch_perf6_starve \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessPerf6StarveTest.gd || fail

  run_step launch_perf6_pace \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessPerf6PaceTest.gd || fail

  # PERF-4 FIX #11: leftover-queue ×7 on the windowed backup clock + deferred
  # day emit. Isolates the live race (TM self-drive before TIB; mark was
  # deferred). Must FAIL on 1cddb51c and PASS on the tip. Also runs inside
  # launch_perf4_live_multi_ai_day.
  run_step launch_perf4_windowed_backup \
    env EOA_PERF4_WINDOWED_BACKUP_ONLY=1 tools/run_godot.sh --headless -s res://scripts/core/HeadlessPerf4LiveMultiAiDayTest.gd || fail

  run_step launch_perf4_live_multi_ai_day \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessPerf4LiveMultiAiDayTest.gd || fail

  run_step launch_ix1_live_stay_alive_tick \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessIx1RoadSpineLiveStayAliveTickTest.gd || fail

  run_step launch_ix1_search_go \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessIx1SearchGoInspectorTest.gd || fail

  run_step launch_ix1_title_esc_begin \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessIx1LivingTitleEscBeginTest.gd || fail

  run_step launch_begin1_title_release \
    tools/run_godot.sh --headless --resolution 1280x740 -s res://scripts/core/HeadlessBegin1TitleReleaseFallthroughTest.gd || fail

  run_step launch_input1_close_click \
    tools/run_godot.sh --headless --path . --resolution 1280x740 \
    -s res://scripts/core/HeadlessInput1CloseClickFallthroughTest.gd || fail

  run_step launch_prod1_button_open \
    tools/run_godot.sh --headless --path . --resolution 1280x800 \
    -s res://scripts/core/HeadlessProd1ButtonOpenTest.gd || fail

  run_step launch_ui_polish1 \
    tools/run_godot.sh --headless --path . --resolution 1280x800 \
    -s res://scripts/core/HeadlessUiPolish1Test.gd || fail

  run_step launch_main_fix1_prod_esc \
    tools/run_godot.sh --headless --path . --resolution 1280x800 \
    -s res://scripts/core/HeadlessMainFix1ProdEscTest.gd || fail

  run_step launch_main_fix1_peace_click \
    tools/run_godot.sh --headless --path . --resolution 1280x800 \
    -s res://scripts/core/HeadlessMainFix1PeaceClickTest.gd || fail

  run_step launch_ix1_spine_complete \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessIx1RoadSpineCompleteTest.gd || fail

  run_step launch_rx1_rhine_crossing \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRx1RhineCrossingTest.gd || fail

  run_step launch_rx1_visibility \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRx1RhineVisibilityTest.gd || fail

  run_step launch_vis1_map_readability tools/run_godot.sh --headless --path . --resolution 1280x720 -s res://scripts/core/HeadlessVis1MapReadabilityTest.gd || fail

  run_step launch_vis2_capital_stars_after_l \
    tools/run_godot.sh --headless --path . --resolution 1280x720 \
    -s res://scripts/core/HeadlessVis2CapitalStarsAfterLTest.gd || fail

  # Dummy --headless cannot capture pixels: the .gd prints RESULT=SKIP.
  # The xvfb wrapper still runs the full ink asserts (same class as other
  # xvfb-only pixel checks: SKIP if no xvfb-run, PASS under Xvfb).
  run_step launch_perf2_star_zoom_px \
    tools/run_godot.sh --headless --path . --resolution 1280x720 \
    -s res://scripts/core/HeadlessPerf2StarZoomPxTest.gd || fail

  run_step launch_perf2_star_zoom_px_xvfb \
    tools/eoa_perf2_star_zoom_px_guard.sh || fail

  run_step launch_wheeldrift1 \
    tools/run_godot.sh --headless --path . --resolution 1280x740 \
    -s res://scripts/core/HeadlessWheelDrift1Test.gd || fail

  run_step launch_input_drag1 \
    tools/run_godot.sh --headless --path . --resolution 1280x740 \
    -s res://scripts/core/HeadlessInputDrag1OsPanTest.gd || fail

  run_step launch_edge2_rim_feel \
    tools/run_godot.sh --headless --path . --resolution 1280x740 \
    -s res://scripts/core/HeadlessEdge2RimFeelTest.gd || fail

  run_step launch_rt1_road_tier \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRt1RoadTierForEdgeTest.gd || fail

  run_step launch_rt1_edge_filter \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRt1RoadEdgeFilterTest.gd || fail

  run_step launch_rt1_no_rebuild \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRt1RoadNoRebuildTest.gd || fail

  run_step launch_roads1_quiet \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRoads1QuietGuard.gd || fail

  run_step launch_roads1_lithuania_stub \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRoads1LithuaniaStubTest.gd || fail

  run_step launch_roads1_supply_legend_layout \
    tools/run_godot.sh --headless --path . --resolution 1280x800 \
    -s res://scripts/core/HeadlessRoads1SupplyLegendLayoutTest.gd || fail

  run_step launch_hwy1_highway_chain \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessHwy1HighwayChainTest.gd || fail

  run_step launch_hwy3_hub_route \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessHwy3HubRouteTest.gd || fail

  run_step launch_hwy3_live_scenario \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessHwy3LiveScenarioTest.gd || fail

  run_step launch_hwy3_supply_toggle_cache \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessHwy3SupplyToggleCacheTest.gd || fail

  run_step launch_live_lon_probe \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessLiveLonProbe.gd || fail

  run_step launch_hwy3_ruhr_legibility \
    tools/eoa_hwy3_ruhr_legibility_guard.sh || fail

  run_step launch_rx1_panel_state \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRx1RhinePanelStateTest.gd || fail

  run_step launch_rx1_pixel \
    tools/eoa_rx1_pixel_guard.sh || fail

  run_step launch_mv1_pixel \
    tools/eoa_mv1_pixel_guard.sh || fail

  run_step launch_mv1_card_up_input \
    tools/eoa_mv1_card_up_input_guard.sh || fail

  run_step launch_rh1_pixel \
    tools/eoa_rh1_pixel_guard.sh || fail

  run_step launch_fac1a_pixel \
    tools/eoa_fac1a_pixel_guard.sh || fail

  run_step launch_rx1_live_stay_alive_tick \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessRx1RhineLiveStayAliveTickTest.gd || fail

  if [[ -n "$LOG_DIR" ]] && [[ -f "$LOG_DIR/launch_assault.log" ]]; then
    if grep -q 'SCRIPT ERROR' "$LOG_DIR/launch_assault.log"; then
      log "FAIL launch_assault has SCRIPT ERROR"
      FAILED=1
    fi
    if ! grep -q 'PASS (failures=0)' "$LOG_DIR/launch_assault.log"; then
      log "FAIL launch_assault missing PASS (failures=0)"
      FAILED=1
    fi
  fi

  if [[ -n "$LOG_DIR" ]] && [[ -f "$LOG_DIR/launch_unit_order.log" ]]; then
    if grep -q 'SCRIPT ERROR' "$LOG_DIR/launch_unit_order.log"; then
      log "FAIL launch_unit_order has SCRIPT ERROR"
      FAILED=1
    fi
    if ! grep -q 'RESULT=PASS' "$LOG_DIR/launch_unit_order.log"; then
      log "FAIL launch_unit_order missing RESULT=PASS"
      FAILED=1
    fi
  fi

  run_step launch_unit_physics_calibration \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessUnitPhysicsCalibrationTest.gd || fail

  run_step launch_designer_validation \
    tools/run_godot.sh --headless -s res://scripts/core/HeadlessDesignerValidationTest.gd || fail

  run_step launch_nation_tags1 \
    tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessNationTags1Test.gd || fail

  run_step launch_victory_paths1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessVictoryPaths1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL launch_victory_paths1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL launch_victory_paths1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step launch_tutorial1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessTutorial1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL launch_tutorial1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL launch_tutorial1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step launch_settings_toggles1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessSettingsToggles1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL launch_settings_toggles1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL launch_settings_toggles1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_ai_prod1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessAiProd1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_ai_prod1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessAiProd1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_ai_prod1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step launch_campaign_loop1_war_gate \
    tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessCampaignLoop1WarGateTest.gd || fail

  run_step launch_campaign_loop1_declare_click \
    tools/run_godot.sh --headless --path . --resolution 1280x800 -s res://scripts/core/HeadlessCampaignLoop1DeclareClickTest.gd || fail

  run_step launch_first20_ux_war_open_fight \
    tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessFirst20UxWarOpenFightTargetTest.gd || fail

  run_step launch_first20_ux_war_justify \
    tools/run_godot.sh --headless --path . --resolution 1280x800 -s res://scripts/core/HeadlessFirst20UxWarJustifyVisibilityTest.gd || fail

  run_step launch_first20_ux_war_march \
    tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessFirst20UxWarMarchArmTest.gd || fail

  run_step launch_campaign_loop1_topbar_fit \
    tools/run_godot.sh --headless --path . --resolution 1280x800 -s res://scripts/core/HeadlessCampaignLoop1TopBarFitTest.gd || fail

  run_step launch_campaign_loop1_capitulation \
    tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessCampaignLoop1CapitulationPeaceTest.gd || fail

  run_step launch_ai_war1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessAiWar1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL launch_ai_war1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL launch_ai_war1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step launch_cl1_siege_hold1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessCl1SiegeHold1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL launch_cl1_siege_hold1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL launch_cl1_siege_hold1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_declare_war_confirm1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessDeclareWarConfirm1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_declare_war_confirm1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessDeclareWarConfirm1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_declare_war_confirm1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_designer_title1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessDesignerTitle1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_designer_title1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessDesignerTitle1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_designer_title1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_dad_build1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessDadBuild1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_dad_build1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessDadBuild1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_dad_build1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_jap_guide1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessJapGuide1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_jap_guide1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessJapGuide1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_jap_guide1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_ita_guide1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessItaGuide1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_ita_guide1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessItaGuide1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_ita_guide1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_history_briefing1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessHistoryBriefing1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_history_briefing1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessHistoryBriefing1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_history_briefing1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_opening_decisions4b bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessOpeningDecisions4bTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_opening_decisions4b SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessOpeningDecisions4bTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_opening_decisions4b missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_first_session_walkthrough_4c bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessFirstSessionWalkthrough4cTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_first_session_walkthrough_4c SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessFirstSessionWalkthrough4cTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_first_session_walkthrough_4c missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_rtt_input_lockup1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessRttInputLockup1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_rtt_input_lockup1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessRttInputLockup1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_rtt_input_lockup1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_b4_dark_gaps1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessB4DarkGaps1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_b4_dark_gaps1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessB4DarkGaps1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_b4_dark_gaps1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_notification_log1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessNotificationLog1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_notification_log1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessNotificationLog1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_notification_log1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_province_construction1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessProvinceConstruction1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_province_construction1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessProvinceConstruction1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_province_construction1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_province_build_alerts_posture_ux bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessProvinceBuildAlertsPostureUxTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_province_build_alerts_posture_ux SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessProvinceBuildAlertsPostureUxTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_province_build_alerts_posture_ux missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_m1_rc2_ui_polish bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessM1Rc2UiPolishTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_m1_rc2_ui_polish SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessM1Rc2UiPolishTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_m1_rc2_ui_polish missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_t04_agents_province_panel bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessT04AgentsProvincePanelTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t04_agents_province_panel SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT04AgentsProvincePanelTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t04_agents_province_panel missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_t0_3_map_render_clamp bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessT03MapRenderClampTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t0_3_map_render_clamp SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT03MapRenderClampTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t0_3_map_render_clamp missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_t14_global_ui_polish bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessT14GlobalUiPolishTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t14_global_ui_polish SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT14GlobalUiPolishTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t14_global_ui_polish missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_t02_ui_input_z_order bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessT02UiInputZOrderTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t02_ui_input_z_order SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT02UiInputZOrderTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t02_ui_input_z_order missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_t05_unit_card_march_supply bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessT05UnitCardMarchSupplyTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t05_unit_card_march_supply SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT05UnitCardMarchSupplyTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t05_unit_card_march_supply missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_t13_alerts_tech_diplo bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessT13AlertsTechDiploTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t13_alerts_tech_diplo SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT13AlertsTechDiploTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t13_alerts_tech_diplo missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_research_completion_ux bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessResearchCompletionUxTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_research_completion_ux SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessResearchCompletionUxTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_research_completion_ux missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_naval_air_card_advisor_polish bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessNavalAirCardAndAdvisorPolishTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_naval_air_card_advisor_polish SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessNavalAirCardAndAdvisorPolishTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_naval_air_card_advisor_polish missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_wave1_4k_ui_polish bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessWave1FourKUiPolishTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_wave1_4k_ui_polish SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessWave1FourKUiPolishTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_wave1_4k_ui_polish missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_pause_menu_edge_pan bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessPauseMenuEdgePanTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_pause_menu_edge_pan SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessPauseMenuEdgePanTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_pause_menu_edge_pan missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_wave2_production_logistics bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessWave2ProductionLogisticsTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_wave2_production_logistics SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessWave2ProductionLogisticsTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_wave2_production_logistics missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_wave3_leaders_tech_agents_diplomacy bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessWave3LeadersTechAgentsDiplomacyTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_wave3_leaders_tech_agents_diplomacy SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessWave3LeadersTechAgentsDiplomacyTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_wave3_leaders_tech_agents_diplomacy missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_mods_loader1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessModsLoader1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_loader1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessModsLoader1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_loader1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_mods_schema1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessModsSchema1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_schema1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessModsSchema1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_schema1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_mods_priority1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessModsPriority1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_priority1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessModsPriority1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_priority1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  run_step headless_mods_priority1b bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessModsPriority1bTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_priority1b SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessModsPriority1bTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_priority1b missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_mods_ui2 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessModsUi2Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_ui2 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessModsUi2Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_ui2 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_mods_ui2_fix1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessModsUi2Fix1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_ui2_fix1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessModsUi2Fix1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_mods_ui2_fix1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_ai_research1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessAiResearch1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_ai_research1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessAiResearch1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_ai_research1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_ai_production1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessAiProduction1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_ai_production1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessAiProduction1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_ai_production1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_research_rules_d1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessResearchRulesD1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_research_rules_d1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessResearchRulesD1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_research_rules_d1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_production_once1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessProductionOnce1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_production_once1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessProductionOnce1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_production_once1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_production_order1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
    flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessProductionOrder1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_production_order1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessProductionOrder1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_production_order1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_production_double_advance1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
    flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessProductionDoubleAdvance1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_production_double_advance1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessProductionDoubleAdvance1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_production_double_advance1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_production_new_campaign1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
    flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessProductionNewCampaign1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_production_new_campaign1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessProductionNewCampaign1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_production_new_campaign1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail
  export -f prod_reset1_check_script_errors
  run_step headless_prod_reset1_live_clock_load bash -c '
    for sw in 0 1; do
      log=$(mktemp)
      echo "[eoa-gates] headless_prod_reset1_live_clock_load EOA_AI_PRODUCTION=$sw"
      XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
        env EOA_UNIT_ORDER_QA=1 EOA_LIVE_F5_EQUIV=1 EOA_AI_PRODUCTION="$sw" tools/run_godot.sh --headless --path . \
        -s res://scripts/core/HeadlessProdReset1LiveClockLoadTest.gd >"$log" 2>&1
      code=$?
      cat "$log"
      if ! prod_reset1_check_script_errors "$log"; then
        echo "[eoa-gates] FAIL headless_prod_reset1_live_clock_load (switch=$sw) SCRIPT ERROR"
        exit 1
      fi
      if ! grep -q "HeadlessProdReset1LiveClockLoadTest: RESULT=PASS" "$log"; then
        echo "[eoa-gates] FAIL headless_prod_reset1_live_clock_load (switch=$sw) missing RESULT=PASS"
        exit 1
      fi
      if [ "$code" -ne 0 ]; then
        exit "$code"
      fi
    done
  ' || fail
  export -nf prod_reset1_check_script_errors

  run_step headless_t12_production_shipyard_ui bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessT12ProductionShipyardUiTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t12_production_shipyard_ui SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT12ProductionShipyardUiTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t12_production_shipyard_ui missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_t15_agents_caps_tech_missions bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessT15AgentsCapsTechMissionsTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t15_agents_caps_tech_missions SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT15AgentsCapsTechMissionsTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t15_agents_caps_tech_missions missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_t11_starting_ports_airfields bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessT11StartingPortsAirfieldsTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_t11_starting_ports_airfields SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessT11StartingPortsAirfieldsTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_t11_starting_ports_airfields missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_ui_scale_readability bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessUiScaleReadabilityTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_ui_scale_readability SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessUiScaleReadabilityTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_ui_scale_readability missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_national_meters_1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessNationalMeters1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_national_meters_1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessNationalMeters1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_national_meters_1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step headless_rc5_panel_tooltip_ux bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . --resolution 1280x800 \
      -s res://scripts/core/HeadlessRc5PanelTooltipUxTest.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL headless_rc5_panel_tooltip_ux SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessRc5PanelTooltipUxTest: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL headless_rc5_panel_tooltip_ux missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step launch_first_fight1 bash -c '
    log=$(mktemp)
    XDG_DATA_HOME="$(mktemp -d)" XDG_CONFIG_HOME="$(mktemp -d)" XDG_CACHE_HOME="$(mktemp -d)" \
      flock -n "${HOME}/.eoa_godot.lock" \
      tools/run_godot.sh --headless --path . \
      -s res://scripts/core/HeadlessFirstFight1Test.gd >"$log" 2>&1
    code=$?
    cat "$log"
    if grep -q "SCRIPT ERROR" "$log"; then
      echo "[eoa-gates] FAIL launch_first_fight1 SCRIPT ERROR"
      exit 1
    fi
    if ! grep -q "HeadlessFirstFight1Test: RESULT=PASS" "$log"; then
      echo "[eoa-gates] FAIL launch_first_fight1 missing RESULT=PASS"
      exit 1
    fi
    exit "$code"
  ' || fail

  run_step launch_campaign_loop1_soak \
    tools/eoa_campaign_loop1_soak.sh || fail

  run_step launch_campaign_loop1_end_screen \
    tools/eoa_campaign_loop1_end_screen_guard.sh || fail

  run_step launch_main_fix1_declare_toast \
    tools/eoa_main_fix1_declare_toast_guard.sh || fail

  if [[ "$WITH_PERF" -eq 1 ]]; then
    # Perf sample is evidence only — soft 30fps FAIL is OK
    run_step map_perf \
      tools/run_godot.sh --headless -s res://scripts/core/HeadlessWorldAccurateMapPerfTest.gd || log "WARN map_perf non-zero (not a hard gate)"
  fi
fi

if [[ "$FAILED" -eq 0 ]]; then
  log "ALL PASSED (full-test machine bar)"
  emit_timing_report
  exit 0
fi
log "FAILED — see steps above"
emit_timing_report
exit 1
