#!/usr/bin/env bash
# 40-pango-stack.sh — Pango + PangoCairo + Cairo + Fontconfig (+ glib/fribidi/expat/pixman)
# via vcpkg, wasm32-emscripten triplet. HIGHEST-RISK stage (no emscripten ports exist).
#
# Why vcpkg first (evidence, not hope):
#  - vcpkg ships ports for all of pango/cairo/fontconfig/glib/fribidi/expat/pixman,
#    a wasm32-emscripten community triplet that chainloads Emscripten.cmake, and
#  - ports/fontconfig/fix-wasm-shared-memory-atomics.patch: the stack HAS been
#    built for wasm before (adds -matomics -mbulk-memory for clang/wasm).
# If this stage fails, the log names the exact wall (historically: glib host
# tools / meson cross files / gio). Fallback text-path work happens ONLY with
# approval and stays rendering-only (SPEC.md: never substitute gameplay).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

STAGE="40-pango-stack"
stage_skip_if_done "$STAGE" && exit 0
stage_begin "$STAGE" "Pango/Cairo/Fontconfig via vcpkg wasm32-emscripten"
preflight

# shellcheck disable=SC1091
source "$WORKDIR/emsdk/ems.env"
export EMSDK="$WORKDIR/emsdk"

VCPKG_DIR="${VCPKG_DIR:-$WORKDIR/vcpkg}"
if [[ ! -d "$VCPKG_DIR" ]]; then
  run_logged "$STAGE" git clone "$VCPKG_REPO" "$VCPKG_DIR"
fi
cd "$VCPKG_DIR"
run_logged "$STAGE" git fetch origin
run_logged "$STAGE" git checkout "$VCPKG_BASELINE"
run_logged "$STAGE" ./bootstrap-vcpkg.sh

# Host tooling the cross-build needs (meson via pip is intentional + pinned at use).
run_logged "$STAGE" python3 -m pip --version
run_logged "$STAGE" ./vcpkg install "vcpkg-tool-meson" --triplet=x64-linux

# Target stack, static, wasm32-emscripten. mut: keep default features OFF except
# cairo[gobject] (pango requires the gobject feature of cairo).
run_logged "$STAGE" ./vcpkg install \
  "fontconfig:$VCPKG_TRIPLET" \
  "cairo[gobject]:$VCPKG_TRIPLET" \
  "pango:$VCPKG_TRIPLET" \
  --triplet="$VCPKG_TRIPLET" || {
    log "Pango-stack build FAILED — preserving log for the M1 report."
    log "Probable failure zone (check first):"
    grep -E "error:|FAILED|meson.*ERROR|glib.*host" "$LOGDIR/$STAGE.log" | tail -30 || true
    fail "Pango-stack stage failed. See $LOGDIR/$STAGE.log — this is Milestone-1 data."
  }

run_logged "$STAGE" ls "$VCPKG_DIR/installed/$VCPKG_TRIPLET/lib/" | grep -E "pango|cairo|fontconfig|glib|fribidi" | sort
log "vcpkg triplet root: $VCPKG_DIR/installed/$VCPKG_TRIPLET (consumed by 50-configure.sh)"

stage_done "$STAGE"
