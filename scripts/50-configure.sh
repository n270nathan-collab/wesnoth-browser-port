#!/usr/bin/env bash
# 50-configure.sh — emcmake configure of the PRISTINE engine. Servers off, single-threaded.
# Asserts o-src is untouched before AND after (configure must live in a separate build dir).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

STAGE="50-configure"
stage_skip_if_done "$STAGE" && exit 0
stage_begin "$STAGE" "emcmake configure (pristine o-src, separate build dir)"
preflight

# shellcheck disable=SC1091
source "$WORKDIR/emsdk/ems.env"
export EMSDK="$WORKDIR/emsdk"

SRC="$WORKDIR/o-src"
cd "$SRC"
[[ -z "$(git status --short)" ]] || fail "o-src dirty before configure — pristine rule violated, aborting"
run_logged "$STAGE" git rev-parse HEAD

PREFIX="$WORKDIR/prefix"
VCPKG_DIR="$WORKDIR/vcpkg"
BLD="$WORKDIR/build-wasm"
rm -rf "$BLD"; mkdir -p "$BLD"
cd "$BLD"

# Single-threaded first (COOP/COEP unconfirmed in production; SPEC.md decided).
# Servers off (MP/campaignd need asio+DB+networking: M7, not M1). Tests off.
# OPEN M1 PORT ITEM (data mounting): this link does NOT preload/mount the
# original game data (no --preload-file, no IDBFS population) and
# 00-fetch-sources.sh only downloads the SourceForge zips to o-data/.
# scripts/browser-smoke.mjs therefore expects FAIL ("no game-data requests")
# until a deliberate port-layer data-staging step is added and recorded here
# with its diff. Do not paper over this with placeholder data.
# NLS off for the FIRST pass only (dodges gettext while proving the link); re-enable
# attempt is a documented follow-up, not a silent cut.
run_logged "$STAGE" emcmake cmake "$SRC" -G Ninja \
  -DCMAKE_BUILD_TYPE=MinSizeRel \
  -DCMAKE_TOOLCHAIN_FILE="$VCPKG_DIR/scripts/buildsystems/vcpkg.cmake" \
  -DVCPKG_TARGET_TRIPLET="$VCPKG_TRIPLET" \
  -DVCPKG_CHAINLOAD_TOOLCHAIN_FILE="$EMSDK/upstream/emscripten/cmake/Modules/Platform/Emscripten.cmake" \
  -DCMAKE_PREFIX_PATH="$PREFIX;$VCPKG_DIR/installed/$VCPKG_TRIPLET" \
  -DCMAKE_FIND_ROOT_PATH="$PREFIX;$VCPKG_DIR/installed/$VCPKG_TRIPLET" \
  -DBOOST_ROOT="$PREFIX" -DBoost_NO_BOOST_CMAKE=OFF \
  -DENABLE_GAME=ON \
  -DENABLE_SERVER=OFF -DENABLE_CAMPAIGN_SERVER=OFF -DENABLE_TESTS=OFF \
  -DENABLE_MYSQL=OFF -DENABLE_NOTIFICATIONS=OFF -DENABLE_NLS=OFF \
  -DENABLE_SYSTEM_LUA=OFF \
  -DCMAKE_CXX_FLAGS="-sUSE_SDL=3 -sDISABLE_EXCEPTION_CATCHING=0" \
  -DCMAKE_EXE_LINKER_FLAGS="-sUSE_SDL=3 -sUSE_SDL_IMAGE=0 -sALLOW_MEMORY_GROWTH=1 -sMAXIMUM_MEMORY=2GB" || {
    log "Configure FAILED — the missing-find_package lines above ARE the M1 blocker list."
    grep -E "Could NOT find|Missing|No package|Error" "$LOGDIR/$STAGE.log" | sort -u | tee -a "$LOGDIR/$STAGE.log" || true
    fail "Configure failed. See $LOGDIR/$STAGE.log — this is Milestone-1 data."
  }

cd "$SRC"
[[ -z "$(git status --short)" ]] || fail "o-src modified by configure — pristine rule violated, aborting"

stage_done "$STAGE"
