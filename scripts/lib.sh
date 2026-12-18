#!/usr/bin/env bash
# lib.sh — shared helpers. Sourced by every stage script. No side effects on source.
set -euo pipefail

# REPO_ROOT = package root (VERSIONS.lock lives here; in the GitHub repo this is the repo root)
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$REPO_ROOT/VERSIONS.lock"

WORKDIR="${WORKDIR:-$REPO_ROOT/work}"
OUTDIR="${OUTDIR:-$REPO_ROOT/out}"
LOGDIR="${LOGDIR:-$OUTDIR/logs}"
MARKDIR="${MARKDIR:-$OUTDIR/markers}"
mkdir -p "$WORKDIR" "$OUTDIR" "$LOGDIR" "$MARKDIR"

# Set by run-all.sh / build.sh / workflow. Defaults = full build (safest assumption).
ONLY_STAGES="${ONLY_STAGES:-00-fetch-sources 10-ports 20-sdl-helpers 30-boost 40-pango-stack 50-configure 60-build-targets 70-smoke}"
BUILD_TARGETS="${BUILD_TARGETS:-wesnoth-common wesnoth-client wesnoth-widgets wesnoth}"
export ONLY_STAGES BUILD_TARGETS

log()  { echo "[$(date -u +%FT%TZ)] $*"; }
stage_begin() { log "=== STAGE $1: $2 ==="; echo "$1" > "$MARKDIR/current-stage"; }
stage_done()  { log "=== STAGE $1 DONE ==="; touch "$MARKDIR/$1.done"; }
stage_skip_if_done() {
  if [[ -f "$MARKDIR/$1.done" && "${FORCE_STAGE:-}" != "$1" ]]; then
    log "=== STAGE $1 already done (marker present), skipping. FORCE_STAGE=$1 to redo. ==="
    return 0
  fi
  return 1
}
run_logged() { # run_logged <stage> <cmd...>: tees stdout+stderr to the stage log
  local stage="$1"; shift
  log "\$ $*"
  "$@" 2>&1 | tee -a "$LOGDIR/$stage.log"
}
fail() { log "FATAL: $*"; exit 1; }

is_engine_build() {
  # FULL spec only when engine-link work is actually requested:
  #  - 60-build-targets building the client/widgets/full-wesnoth targets, or 70-smoke.
  # T0/T1, and T2 (60 building wesnoth-common only), use the diagnostic spec.
  case " $ONLY_STAGES " in
    *" 60-build-targets "*|*" 70-smoke "*) ;;
    *) return 1 ;;
  esac
  case " $BUILD_TARGETS " in
    *" wesnoth-client "*|*" wesnoth-widgets "*|*" wesnoth "*) return 0 ;;
  esac
  return 1
}

is_light_probe() {
  # T0 only: stages are a subset of {00-fetch-sources, 10-ports} — no deps
  # (20/30/40), no engine (50/60/70), no game-data download. This is the ONLY
  # tier a standard GitHub-hosted runner (~14 GB SSD, 16 GB RAM, 4 vCPU) can meet.
  case " $ONLY_STAGES " in
    *" 20-sdl-helpers "*|*" 30-boost "*|*" 40-pango-stack "*|*" 50-configure "*|*" 60-build-targets "*|*" 70-smoke "*) return 1 ;;
  esac
  case " $ONLY_STAGES " in
    *" 00-fetch-sources "*|*" 10-ports "*) return 0 ;;
  esac
  return 1
}

preflight_kind() { # classification only (no machine checks): LIGHT | DIAGNOSTIC | FULL
  if is_engine_build; then echo "FULL";
  elif is_light_probe; then echo "LIGHT";
  else echo "DIAGNOSTIC"; fi
}

preflight() { # machine-spec guard, checked BEFORE downloads/builds in every stage.
  # LIGHT 10GB/8GB/2cpu (T0 only, fits standard hosted runner) |
  # DIAGNOSTIC 60GB/16GB/4cpu (T1/T2; large or self-hosted ONLY) |
  # FULL 150GB/32GB/8cpu (T3/T4/ALL; never weakened to fit a small runner).
  local disk="" ram="" cores="" mode=""
  local kind; kind="$(preflight_kind)"
  if [[ -n "${NEED_DISK_GB:-}" || -n "${NEED_RAM_GB:-}" || -n "${NEED_CORES:-}" ]]; then
    disk="${NEED_DISK_GB:-150}"; ram="${NEED_RAM_GB:-32}"; cores="${NEED_CORES:-8}"
    mode="explicit-override kind=$kind"
  elif [[ "$kind" == "FULL" ]]; then
    disk="150"; ram="32"; cores="8"; mode="FULL (engine link requested)"
  elif [[ "$kind" == "LIGHT" ]]; then
    disk="10"; ram="8"; cores="2"
    mode="DIAGNOSTIC-LIGHT (T0 probe only; sized to fit a standard GitHub-hosted runner)"
  else
    disk="60"; ram="16"; cores="4"
    mode="DIAGNOSTIC (T1 deps / T2-only; a standard hosted runner CANNOT meet this — use a large or self-hosted machine)"
  fi
  local free_gb ram_gb cores_now
  free_gb=$(df -BG "$WORKDIR" | awk 'NR==2{gsub("G",""); print $4}')
  ram_gb=$(free -g | awk '/^Mem:/{print $2}')
  cores_now=$(nproc 2>/dev/null || echo 0)
  log "preflight [$mode]: disk free ${free_gb}G (need ${disk}G), RAM ${ram_gb}G (need ${ram}G), cores ${cores_now} (need ${cores})"
  local hint="See README.md runner table. kind=$kind stages=[$ONLY_STAGES] targets=[$BUILD_TARGETS]"
  if (( free_gb < disk )); then
    fail "only ${free_gb}G free in $WORKDIR (need ${disk}G for [$mode]). $hint"
  fi
  if (( ram_gb < ram )); then
    fail "only ${ram_gb}G RAM (need ${ram}G for [$mode]). Boost/Pango/engine links will OOM. $hint"
  fi
  if (( cores_now < cores )); then
    fail "only ${cores_now} CPU cores (need ${cores} for [$mode]). $hint"
  fi
}

record_versions() { # stamp the build report with everything that identifies this run
  {
    echo "{"
    echo "  \"date_utc\": \"$(date -u +%FT%TZ)\","
    echo "  \"wesnoth_commit\": \"$WESNOTH_COMMIT\","
    echo "  \"emsdk_version\": \"$EMSDK_VERSION\","
    echo "  \"vcpkg_baseline\": \"$VCPKG_BASELINE\","
    echo "  \"sdl_image\": \"$SDL_IMAGE_TAG\","
    echo "  \"sdl_mixer\": \"$SDL_MIXER_TAG\","
    echo "  \"boost\": \"$BOOST_VERSION\","
    echo "  \"emcc\": \"$(emcc --version 2>/dev/null | head -1 || echo MISSING)\","
    echo "  \"cmake\": \"$(cmake --version 2>/dev/null | head -1 || echo MISSING)\","
    echo "  \"host\": \"$(uname -a)\""
    echo "}"
  } > "$OUTDIR/build-report-stub.json"
  log "wrote $OUTDIR/build-report-stub.json"
}
