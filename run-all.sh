#!/usr/bin/env bash
# run-all.sh — runs the requested stages in order. Resume-safe via out/markers.
# ONLY_STAGES: space-separated stage script basenames (no .sh).
# BUILD_TARGETS: space-separated CMake targets for 60-build-targets.
#   T2 = wesnoth-common | T3 = wesnoth-client wesnoth-widgets | T4 = wesnoth (+70-smoke)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
chmod +x scripts/*.sh

ONLY_STAGES="${ONLY_STAGES:-00-fetch-sources 10-ports 20-sdl-helpers 30-boost 40-pango-stack 50-configure 60-build-targets 70-smoke}"
BUILD_TARGETS="${BUILD_TARGETS:-wesnoth-common wesnoth-client wesnoth-widgets wesnoth}"
export ONLY_STAGES BUILD_TARGETS

# Game data (~617 MB) is only needed from configure/engine stages on.
# Auto-skip its download for T0/T1 diagnostic runs; 00-fetch-sources logs the skip.
case " $ONLY_STAGES " in
  *" 50-configure "*|*" 60-build-targets "*|*" 70-smoke "*)
    export SKIP_DATA="${SKIP_DATA:-0}" ;;
  *)
    export SKIP_DATA="${SKIP_DATA:-1}" ;;
esac

echo "run-all: stages=[$ONLY_STAGES] targets=[$BUILD_TARGETS] SKIP_DATA=$SKIP_DATA"
for s in $ONLY_STAGES; do
  [[ -x "scripts/$s.sh" ]] || { echo "FATAL: unknown stage '$s' (no scripts/$s.sh)"; exit 2; }
  "./scripts/$s.sh"
done
echo "ALL REQUESTED STAGES DONE. See out/build-report.json + out/logs/."
