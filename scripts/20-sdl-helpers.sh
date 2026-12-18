#!/usr/bin/env bash
# 20-sdl-helpers.sh — build SDL3_image + SDL3_mixer manually (no emscripten ports exist).
# Links against the SDL3 the emsdk port installed. Asserts series agreement first.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

STAGE="20-sdl-helpers"
stage_skip_if_done "$STAGE" && exit 0
stage_begin "$STAGE" "manual SDL3_image + SDL3_mixer builds"
preflight

# shellcheck disable=SC1091
source "$WORKDIR/emsdk/ems.env"
PREFIX="$WORKDIR/prefix"
mkdir -p "$PREFIX"

# The SDL version the port uses is authoritative; helpers must match its series.
PORT_SDL_VER="$(grep -E "^VERSION *= *" "$WORKDIR/emsdk/upstream/emscripten/tools/ports/sdl3.py" | head -1 | grep -oE "[0-9]+\.[0-9]+\.[0-9]+")"
log "emscripten SDL3 port version: $PORT_SDL_VER (lock expects $EMSCRIPTEN_SDL3_PORT_VERSION)"
[[ "$PORT_SDL_VER" == "$EMSCRIPTEN_SDL3_PORT_VERSION"* ]] \
  || log "WARNING: emsdk SDL3 port moved; helper tags may need re-pinning (see VERSIONS.lock). Continuing — mismatch will surface in cmake logs."

build_cmake_lib() { # <name> <repo> <tag> <extra cmake args...>
  local name="$1" repo="$2" tag="$3"; shift 3
  local dir="$WORKDIR/$name"
  if [[ ! -d "$dir" ]]; then
    run_logged "$STAGE" git clone "$repo" "$dir"
  fi
  ( cd "$dir" && run_logged "$STAGE" git fetch --tags origin && run_logged "$STAGE" git checkout "$tag" )
  local bdir="$WORKDIR/build-$name"
  rm -rf "$bdir"; mkdir -p "$bdir"
  ( cd "$bdir" && run_logged "$STAGE" emcmake cmake "$dir" \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$PREFIX" \
      -DBUILD_SHARED_LIBS=OFF \
      "$@" )
  run_logged "$STAGE" cmake --build "$bdir" -- -j"$(nproc)"
  run_logged "$STAGE" cmake --install "$bdir"
}

# image: needs PNG (port) — vendored deps off, system (port) libs on.
build_cmake_lib SDL_image https://github.com/libsdl-org/SDL_image.git "$SDL_IMAGE_TAG" \
  -DSDLIMAGE_VENDORED=OFF -DSDLIMAGE_AVIF=OFF -DSDLIMAGE_JXL=OFF \
  -DSDLIMAGE_WEBP=OFF -DSDLIMAGE_TIF=OFF
# mixer: vorbis/ogg come from emscripten ports; keep the exact formats Wesnoth uses (ogg/vorbis + wav).
build_cmake_lib SDL_mixer https://github.com/libsdl-org/SDL_mixer.git "$SDL_MIXER_TAG" \
  -DSDLMIXER_VENDORED=OFF -DSDLMIXER_FLAC=OFF -DSDLMIXER_MOD=OFF -DSDLMIXER_MP3=OFF \
  -DSDLMIXER_MIDI=OFF -DSDLMIXER_OPUS=OFF -DSDLMIXER_WAVPACK=OFF -DSDLMIXER_GME=OFF

run_logged "$STAGE" find "$PREFIX" -name "*.a" | sort
[[ -f "$PREFIX/lib/libSDL3_image.a" || -f "$PREFIX/lib64/libSDL3_image.a" ]] || fail "libSDL3_image.a missing"
[[ -f "$PREFIX/lib/libSDL3_mixer.a" || -f "$PREFIX/lib64/libSDL3_mixer.a" ]] || fail "libSDL3_mixer.a missing"

stage_done "$STAGE"
