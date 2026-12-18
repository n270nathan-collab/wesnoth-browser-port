#!/usr/bin/env bash
# 10-ports.sh — emsdk install (pinned) + first-party emscripten ports + T0 sanity.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

STAGE="10-ports"
stage_skip_if_done "$STAGE" && exit 0
stage_begin "$STAGE" "emsdk + first-party ports + T0 hello_sdl"
preflight

EMSDK_DIR="${EMSDK_DIR:-$WORKDIR/emsdk}"
if [[ ! -d "$EMSDK_DIR" ]]; then
  run_logged "$STAGE" git clone https://github.com/emscripten-core/emsdk.git "$EMSDK_DIR"
fi
cd "$EMSDK_DIR"
run_logged "$STAGE" git fetch --tags origin
run_logged "$STAGE" git checkout "$EMSDK_GIT_TAG"
run_logged "$STAGE" ./emsdk install "$EMSDK_VERSION"
run_logged "$STAGE" ./emsdk activate "$EMSDK_VERSION"
# shellcheck disable=SC1091
source ./ems.env
emcc --version | tee -a "$LOGDIR/$STAGE.log"
record_versions

# Prebuild the ports the engine needs that emscripten ships (single-threaded first).
# NOTE: embind/ports build on demand; explicit prebuild here fails fast with a clean log.
cat > "$WORKDIR/t0_hello.c" <<'EOF'
#include <SDL3/SDL.h>
int main(void) {
  if (!SDL_Init(SDL_INIT_VIDEO)) return 1;
  SDL_Window *w = SDL_CreateWindow("t0", 640, 480, 0);
  if (!w) return 2;
  SDL_Delay(100);
  SDL_DestroyWindow(w);
  SDL_Quit();
  return 0;
}
EOF
run_logged "$STAGE" emcc "$WORKDIR/t0_hello.c" -o "$WORKDIR/t0_hello.html" \
  -sUSE_SDL=3 -sUSE_FREETYPE=1 -sUSE_HARFBUZZ=1 \
  -sUSE_VORBIS=1 -sUSE_OGG=1 -sUSE_LIBPNG=1 -sUSE_ZLIB=1 -sUSE_ICU=1
[[ -f "$WORKDIR/t0_hello.wasm" ]] || fail "T0 failed: no wasm emitted"
run_logged "$STAGE" ls -la "$WORKDIR/t0_hello.wasm"
log "T0 OK: hello_sdl linked against SDL3 port (freetype/harfbuzz/vorbis/ogg/png/zlib/icu pulled as ports)"

stage_done "$STAGE"
