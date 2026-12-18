#!/usr/bin/env bash
# 60-build-targets.sh — builds ONLY the targets in $BUILD_TARGETS (default: all four).
# T2 = wesnoth-common (smallest genuine engine artifact) -> T3 = client + widgets -> T4 = link.
# No mocks: every target is upstream code compiled by emcc. Per-target markers allow resume.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

STAGE="60-build-targets"
stage_begin "$STAGE" "targets: $BUILD_TARGETS"
preflight

# shellcheck disable=SC1091
source "$WORKDIR/emsdk/ems.env"
BLD="$WORKDIR/build-wasm"
[[ -f "$BLD/build.ninja" ]] || fail "no configured build dir (run 50-configure first)"

# Expected link output per target (upstream src/CMakeLists.txt: add_library(<name> STATIC ...)).
expected_artifact() {
  case "$1" in
    wesnoth) echo "wesnoth.wasm" ;;
    *) echo "lib$1.a" ;;
  esac
}

for t in $BUILD_TARGETS; do
  marker="$MARKDIR/60-$t.done"
  if [[ -f "$marker" && "${FORCE_STAGE:-}" != "60-$t" ]]; then
    log "--- target $t already built (marker present), skipping ---"
    continue
  fi
  log "--- building target: $t ---"
  run_logged "$STAGE" cmake --build "$BLD" --target "$t" -- -j"$(nproc)" -k 0 || {
    log "TARGET $t FAILED — first hard errors:"
    grep -E "error:|FAILED:" "$LOGDIR/$STAGE.log" | head -20 || true
    fail "Target $t failed. See $LOGDIR/$STAGE.log — this is Milestone-1 data."
  }
  want="$(expected_artifact "$t")"
  found="$(find "$BLD" -name "$want" | head -1)"
  [[ -n "$found" ]] || fail "target $t reported success but $want not found — aborting (no fake passes)"
  run_logged "$STAGE" ls -la "$found"
  touch "$marker"
  log "--- target $t OK: $found ---"
done
touch "$MARKDIR/$STAGE.done"
log "=== STAGE $STAGE DONE (targets: $BUILD_TARGETS) ==="
