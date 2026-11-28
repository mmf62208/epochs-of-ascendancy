#!/usr/bin/env bash
# RNG-DRIFT-C1 twin-run harness. One Godot at a time, only via tools/run_godot.sh.
# Modes: control | preview | seeds | both (control then preview).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
MODE="${1:-both}"
SEED="${RNG_TWIN_SEED:-1}"
DAYS="${RNG_TWIN_DAYS:-30}"
K="${RNG_TWIN_K:-12}"
LOCK="${HOME}/.eoa_godot.lock"

wait_godot_idle() {
  local n=0
  while pgrep -af 'Godot_v4|Godot-4.7|/Applications/godot' >/dev/null || ls /tmp/GODOT_BUSY_* >/dev/null 2>&1; do
    n=$((n + 1))
    echo "eoa_rng_drift_twin1: waiting for Godot idle (poll ${n}, 60s)" >&2
    pgrep -af 'Godot_v4|Godot-4.7|/Applications/godot' >&2 || true
    ls /tmp/GODOT_BUSY_* 2>/dev/null >&2 || true
    sleep 60
  done
}

run_mode() {
  local mode="$1"
  wait_godot_idle
  local tmp
  tmp="$(mktemp)"
  local xdg
  xdg="$(mktemp -d)"
  echo "eoa_rng_drift_twin1: mode=${mode} seed=${SEED} days=${DAYS} k=${K} xdg=${xdg}"
  set +e
  timeout 1800 flock -n "${LOCK}" \
    env XDG_DATA_HOME="${xdg}" XDG_CACHE_HOME="${xdg}/cache" \
        RNG_TWIN_MODE="${mode}" RNG_TWIN_SEED="${SEED}" RNG_TWIN_DAYS="${DAYS}" RNG_TWIN_K="${K}" \
        "${ROOT}/tools/run_godot.sh" --headless --path . \
        -s res://scripts/core/HeadlessRngDriftTwin1Test.gd >"${tmp}" 2>&1
  local ec=$?
  set -e
  cat "${tmp}"
  if grep -q "SCRIPT ERROR" "${tmp}"; then
    rm -f "${tmp}"
    echo "HeadlessRngDriftTwin1Test: RESULT=FAIL script error mode=${mode}" >&2
    return 1
  fi
  if [[ "${ec}" -eq 124 ]]; then
    rm -f "${tmp}"
    echo "HeadlessRngDriftTwin1Test: RESULT=FAIL timeout mode=${mode}" >&2
    return 1
  fi
  if ! grep -q "RNG_TWIN " "${tmp}"; then
    if [[ "${mode}" != "seeds" ]]; then
      rm -f "${tmp}"
      echo "HeadlessRngDriftTwin1Test: RESULT=FAIL missing RNG_TWIN line mode=${mode}" >&2
      return 1
    fi
  fi
  if [[ "${ec}" -ne 0 ]]; then
    rm -f "${tmp}"
    return "${ec}"
  fi
  if ! grep -q "RNG_TWIN_RESULT=PASS" "${tmp}"; then
    rm -f "${tmp}"
    echo "HeadlessRngDriftTwin1Test: RESULT=FAIL missing PASS mode=${mode}" >&2
    return 1
  fi
  rm -f "${tmp}"
  return 0
}

case "${MODE}" in
  control|preview|seeds)
    run_mode "${MODE}"
    ;;
  both)
    run_mode control
    run_mode preview
    ;;
  *)
    echo "usage: $0 [control|preview|seeds|both]" >&2
    exit 2
    ;;
esac
