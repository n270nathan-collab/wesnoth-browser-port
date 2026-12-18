#!/usr/bin/env bash
# 00-fetch-sources.sh — pristine upstream checkout + submodules + game data.
# NEVER modifies o-src after checkout (scripts assert cleanliness before configure).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/lib.sh"

STAGE="00-fetch-sources"
stage_skip_if_done "$STAGE" && exit 0
stage_begin "$STAGE" "fetch pristine upstream + submodules + game data"
preflight

SRC="$WORKDIR/o-src"
if [[ ! -d "$SRC/.git" ]]; then
  run_logged "$STAGE" git clone --recurse-submodules "$WESNOTH_REPO" "$SRC"
fi
cd "$SRC"
run_logged "$STAGE" git fetch origin "$WESNOTH_COMMIT"
run_logged "$STAGE" git checkout "$WESNOTH_COMMIT"
run_logged "$STAGE" git submodule update --init --recursive
# verify submodule pins match the lock file
run_logged "$STAGE" git submodule status
git submodule status | grep -q "$WESNOTH_SUBMODULE_LUA" \
  || fail "lua submodule mismatch (expected $WESNOTH_SUBMODULE_LUA)"
git submodule status | grep -q "$WESNOTH_SUBMODULE_MARIADBPP" \
  || fail "mariadbpp submodule mismatch (expected $WESNOTH_SUBMODULE_MARIADBPP)"
[[ -z "$(git status --short)" ]] || fail "o-src is dirty after checkout — aborting (pristine rule)"

# ---- game data (download-once, verify, keep zips). Skipped for T0/T1 runs. ----
DATA="$WORKDIR/o-data"
mkdir -p "$DATA"
cd "$DATA"
if [[ "${SKIP_DATA:-0}" == "1" ]]; then
  log "SKIP_DATA=1: game-data download skipped (diagnostic run; engine stages will fetch it)"
else
  fetch_sf() { # fetch_sf <filename> <project-path...>  (curl follows the SF 302 to a mirror)
  local f="$1" path="$2"
  if [[ -f "$f" ]]; then log "$f already present, skipping download"; return 0; fi
  run_logged "$STAGE" curl -Lf --retry 5 --retry-delay 5 -o "$f" \
    "https://sourceforge.net/projects/wesnoth/files/$path/$f/download"
}
fetch_sf master.zip "wesnoth/wesnoth-1.19.29/android-data"
fetch_sf patch.zip  "wesnoth/wesnoth-1.19.29/android-data"
fetch_sf music.zip  "android-music"
cp "$REPO_ROOT/data.sha256" ./data.sha256
run_logged "$STAGE" sha256sum -c data.sha256 --ignore-missing
# music.zip has md5+sha1 only (see data.sha256 header):
echo "6d992cbb1310c41889dce8cea7e9119f  music.zip" | run_logged "$STAGE" md5sum -c -
echo "3dbe3a34aa68bbd163ff9913964d0b7e23df1e6c  music.zip" | run_logged "$STAGE" sha1sum -c -
run_logged "$STAGE" ls -la "$DATA"
fi

stage_done "$STAGE"
