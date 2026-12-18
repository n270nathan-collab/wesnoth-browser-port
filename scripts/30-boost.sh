#!/usr/bin/env bash
# 30-boost.sh — build the compiled Boost libs the engine links (1.88.0, matching the APK).
# HIGHEST STRUCTURAL RISK after Pango: Boost.Context/Coroutine have no wasm backend.
# This script attempts the documented emscripten path and PRESERVES the failure log.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

STAGE="30-boost"
stage_skip_if_done "$STAGE" && exit 0
stage_begin "$STAGE" "Boost 1.88 compiled libs for wasm32-emscripten"
preflight

# shellcheck disable=SC1091
source "$WORKDIR/emsdk/ems.env"
PREFIX="$WORKDIR/prefix"
BDIR="$WORKDIR/boost_1_88_0"
if [[ ! -d "$BDIR" ]]; then
  run_logged "$STAGE" curl -Lf --retry 5 -o "$WORKDIR/boost.tar.bz2" "$BOOST_TARBALL"
  run_logged "$STAGE" tar -xjf "$WORKDIR/boost.tar.bz2" -C "$WORKDIR"
fi
cd "$BDIR"
if [[ ! -x b2 ]]; then
  run_logged "$STAGE" emconfigure ./bootstrap.sh --prefix="$PREFIX"
fi
# Engine-required components (root CMakeLists.txt BOOST_REQ_COMPONENTS) + system.
# NOTE: `context`/`coroutine` are attempted deliberately — if their asm has no wasm
# target this is THE M1 finding. The log is the deliverable; do not pre-exclude them.
run_logged "$STAGE" emconfigure ./b2 \
  toolset=emscripten \
  link=static threading=single runtime-link=static \
  --prefix="$PREFIX" --layout=system \
  -j"$(nproc)" \
  --with-iostreams --with-program_options --with-regex --with-thread --with-random \
  --with-coroutine --with-locale --with-filesystem --with-graph \
  --with-system --with-chrono --with-atomic --with-charconv \
  cxxflags="-sDISABLE_EXCEPTION_CATCHING=0" \
  install || {
    log "Boost build FAILED — preserving log for the M1 report (expected risk: context/coroutine asm)."
    log "Failing compile unit(s):"
    grep -E "error:|Error [0-9]|failed" "$LOGDIR/$STAGE.log" | tail -30 || true
    fail "Boost stage failed. See $LOGDIR/$STAGE.log — this is Milestone-1 data."
  }

run_logged "$STAGE" find "$PREFIX" -name "libboost_*.a" | sort
# sanity: the exact libs libmain.so needed on Android, minus system (header-only now):
for lib in regex filesystem locale thread coroutine context random program_options iostreams graph; do
  ls "$PREFIX"/lib*/libboost_"$lib".a >/dev/null 2>&1 \
    && log "boost_$lib OK" \
    || log "WARNING: libboost_$lib.a missing — engine link will confirm whether it matters"
done

stage_done "$STAGE"
