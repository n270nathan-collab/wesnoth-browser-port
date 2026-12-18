#!/usr/bin/env bash
# build.sh — one-command driver for the Docker path.
#   ./build.sh                         full build (T0..T4 + report)
#   ./build.sh --stage T0|T1|T2|T3|T4   stop after that milestone (T2 = first genuine
#                                      engine artifact: wesnoth-common + verified .a)
#   ./build.sh --shell                  debug shell inside the pinned toolchain
#   ./build.sh --runtime podman         use podman instead of docker
# Completed stages/targets are skipped via markers (resume-safe).
set -euo pipefail
RUNTIME="docker"; STAGE="ALL"; SHELLMODE=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --stage) STAGE="$2"; shift 2;;
    --shell) SHELLMODE=1; shift;;
    --runtime) RUNTIME="$2"; shift 2;;
    *) echo "usage: build.sh [--stage T0|T1|T2|T3|T4] [--shell] [--runtime docker|podman]"; exit 2;;
  esac
done
PKG="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMG="wesnoth-wasm-m1:7.0.4"

# NOTE: out/ is bind-mounted at RUNTIME, never baked into the image. If out/ already
# holds logs from a previous run, docker sends them as build context (slow but harmless);
# move out/ aside if the build step feels sluggish.
"$RUNTIME" build -t "$IMG" "$PKG"
# Persistence model (resume across stages and across container runs):
#  - named volume wesnoth-m1-work  -> /work : o-src, o-data, build-wasm, prefix,
#    emsdk, vcpkg, boost (everything the stages produce under /work)
#  - bind mount $PKG/out -> /out  : logs, markers, reports (visible on the host)
# So: T2 writes checkout+build dir into the volume, the container exits, and a
# later T3/T4 container reattaches the SAME volume and resumes via markers.
CACHE_ARGS=(-v wesnoth-m1-work:/work)
if [[ "$SHELLMODE" == "1" ]]; then
  exec "$RUNTIME" run --rm -it "${CACHE_ARGS[@]}" -v "$PKG/out:/out" "$IMG" bash
fi
ONLY=""; TARGETS=""
case "$STAGE" in
  T0) ONLY="00-fetch-sources 10-ports"
      TARGETS="wesnoth-common" ;;
  T1) ONLY="00-fetch-sources 10-ports 20-sdl-helpers 30-boost 40-pango-stack"
      TARGETS="wesnoth-common" ;;
  T2) ONLY="00-fetch-sources 10-ports 20-sdl-helpers 30-boost 40-pango-stack 50-configure 60-build-targets"
      TARGETS="wesnoth-common" ;;
  T3) ONLY="50-configure 60-build-targets"
      TARGETS="wesnoth-client wesnoth-widgets" ;;
  T4) ONLY="50-configure 60-build-targets 70-smoke"
      TARGETS="wesnoth" ;;
  ALL) ONLY="00-fetch-sources 10-ports 20-sdl-helpers 30-boost 40-pango-stack 50-configure 60-build-targets 70-smoke"
       TARGETS="wesnoth-common wesnoth-client wesnoth-widgets wesnoth" ;;
  *) echo "unknown stage $STAGE (want T0|T1|T2|T3|T4)"; exit 2;;
esac
mkdir -p "$PKG/out"
"$RUNTIME" run --rm "${CACHE_ARGS[@]}" -v "$PKG/out:/out" \
  -e "ONLY_STAGES=$ONLY" -e "BUILD_TARGETS=$TARGETS" "$IMG" ./run-all.sh
